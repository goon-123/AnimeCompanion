//! Text and shapes drawn on a bitmap's canvas: Paint's text settings, fonts
//! loaded with `Typeface.createFromFile`, `measureText`, `drawText`,
//! `drawRect`, `drawRoundRect`, `drawCircle`, `RectF` and `Canvas.scale`.
//! MangaMachina redraws an SVG overlay (rounded boxes and outlined text in
//! the site's own font) onto every page before showing it.
//!
//! Shapes and glyph outlines are mapped through the canvas transform and
//! filled with an anti-aliased coverage rasterizer. Strokes are the band of
//! the given width around the filled shape (round joins), as Skia draws
//! them for the closed contours used here.
use ab_glyph::{Font, FontRef, GlyphId, OutlineCurve};
use ab_glyph_rasterizer::{point, Point, Rasterizer};
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::sync::OnceLock;

type R = Result<JValue, NatErr>;
const PAINT: &str = "Landroid/graphics/Paint;";
const TEXT_PAINT: &str = "Landroid/text/TextPaint;";
const CANVAS: &str = "Landroid/graphics/Canvas;";
const RECTF: &str = "Landroid/graphics/RectF;";
const TYPEFACE: &str = "Landroid/graphics/Typeface;";
const METRICS: &str = "Landroid/graphics/Paint$FontMetrics;";
const JOIN: &str = "Landroid/graphics/Paint$Join;";
const CAP: &str = "Landroid/graphics/Paint$Cap;";
const ALIGN: &str = "Landroid/graphics/Paint$Align;";
/// A paint's text settings, kept in an object at the end of its fields
/// (after any color filter values, see image_filter_compat).
const TEXT_STATE: &str = "Lapp/animecompanion/PaintText;";
const FONT_LIMIT: usize = 32 * 1024 * 1024;
/// Bounds the work of one draw call (raster cells times stroke offsets).
const AREA_LIMIT: usize = 16_000_000;
const MAX_STROKE_RADIUS: f32 = 32.0;
const ANTI_ALIAS_FLAG: i32 = 1;
const FAKE_BOLD_TEXT_FLAG: i32 = 0x20;
/// Typeface styles, as `Typeface.BOLD` and `Typeface.ITALIC`.
const BOLD: i32 = 1;
const ITALIC: i32 = 2;
const FILL: i32 = 0;
const STROKE: i32 = 1;
const ROUND: i32 = 1;

// Slots of the text state object.
const TYPEFACE_SLOT: usize = 0;
const SCALE_X: usize = 1;
const ALIGN_SLOT: usize = 2;
const JOIN_SLOT: usize = 3;
const FLAGS: usize = 4;
const SKEW_X: usize = 5;
const CAP_SLOT: usize = 6;

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}
fn float(value: JValue) -> f32 {
    match value {
        JValue::Float(v) => v,
        JValue::Int(v) => f32::from_bits(v as u32),
        JValue::Double(v) => v as f32,
        _ => 0.0,
    }
}
fn int(value: JValue) -> i32 {
    match value {
        JValue::Int(v) => v,
        JValue::Long(v) => v as i32,
        _ => 0,
    }
}
fn unsupported(vm: &mut Vm, message: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/lang/UnsupportedOperationException;", message))
}
fn charge(vm: &mut Vm, cells: usize) -> Result<(), NatErr> {
    let cost = (cells / 16 + 1) as i64;
    if cells > AREA_LIMIT || vm.budget <= cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}
/// An enum constant's ordinal: shim enums are plain ints, ours are Enum objects.
fn ordinal(vm: &Vm, value: JValue) -> i32 {
    match value {
        JValue::Int(v) => v,
        JValue::Obj(_) => match vm.payload_of(value) {
            Some(Native::Enum { ordinal, .. }) => ordinal,
            _ => 0,
        },
        _ => 0,
    }
}

// ---- Paint text state ----

fn is_state(vm: &Vm, value: JValue) -> bool {
    let JValue::Obj(id) = value else { return false };
    vm.arena
        .objects
        .get(id as usize)
        .is_some_and(|o| vm.str_of(vm.classes[o.class as usize].descriptor) == TEXT_STATE)
}
fn state_of(vm: &Vm, paint: JValue) -> Option<u32> {
    let object = vm.arena.objects.get(paint.as_obj() as usize)?;
    let last = *object.fields.last()?;
    is_state(vm, last).then(|| last.as_obj())
}
fn default_state(flags: i32) -> Vec<JValue> {
    vec![
        JValue::Null,
        JValue::Float(1.0),
        JValue::Int(0),
        JValue::Int(0),
        JValue::Int(flags),
        JValue::Float(0.0),
        JValue::Int(0),
    ]
}
fn state_mut(vm: &mut Vm, paint: JValue) -> Result<u32, NatErr> {
    if paint.is_null_ref() {
        return Err(npe(vm));
    }
    if let Some(id) = state_of(vm, paint) {
        return Ok(id);
    }
    let state = vm
        .alloc_native(TEXT_STATE, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[state.as_obj() as usize].fields = default_state(0);
    vm.arena.objects[paint.as_obj() as usize].fields.push(state);
    Ok(state.as_obj())
}
fn get(vm: &Vm, paint: JValue, slot: usize) -> JValue {
    state_of(vm, paint)
        .and_then(|id| vm.arena.objects[id as usize].fields.get(slot).copied())
        .unwrap_or_else(|| default_state(0)[slot])
}
fn set(vm: &mut Vm, paint: JValue, slot: usize, value: JValue) -> Result<(), NatErr> {
    let id = state_mut(vm, paint)?;
    vm.arena.objects[id as usize].fields[slot] = value;
    Ok(())
}
/// `Paint(Paint)` copies the fields; the copy gets its own text state.
pub(super) fn detach_text_state(vm: &mut Vm, paint: JValue) -> Result<(), JvmError> {
    let Some(shared) = state_of(vm, paint) else {
        return Ok(());
    };
    let values = vm.arena.objects[shared as usize].fields.clone();
    let state = vm.alloc_native(TEXT_STATE, Native::Opaque)?;
    vm.arena.objects[state.as_obj() as usize].fields = values;
    if let Some(last) = vm.arena.objects[paint.as_obj() as usize].fields.last_mut() {
        *last = state;
    }
    Ok(())
}
/// Paint.setColorFilter replaces the filter values and keeps the text state.
pub(super) fn keep_text_state(vm: &Vm, paint: JValue, mut fields: Vec<JValue>) -> Vec<JValue> {
    if let Some(id) = state_of(vm, paint) {
        fields.push(JValue::Obj(id));
    }
    fields
}

struct Style {
    color: u32,
    text_size: f32,
    stroke_width: f32,
    style: i32,
    scale_x: f32,
    skew_x: f32,
    align: i32,
    anti_alias: bool,
}
fn style(vm: &mut Vm, paint: JValue) -> Result<Style, NatErr> {
    let Some(Native::Paint {
        color,
        text_size,
        stroke_width,
        style,
    }) = vm.payload_of(paint)
    else {
        return Err(npe(vm));
    };
    Ok(Style {
        color: color as u32,
        text_size,
        stroke_width,
        style,
        scale_x: float(get(vm, paint, SCALE_X)),
        skew_x: float(get(vm, paint, SKEW_X)),
        align: int(get(vm, paint, ALIGN_SLOT)),
        anti_alias: int(get(vm, paint, FLAGS)) & ANTI_ALIAS_FLAG != 0,
    })
}

fn paint_new_flags(vm: &mut Vm, args: &[JValue]) -> R {
    super::graphics_compat::paint_new(vm, &args[..1])?;
    let flags = args.get(1).map_or(0, |v| int(*v));
    set(vm, args[0], FLAGS, JValue::Int(flags))?;
    Ok(JValue::Null)
}
fn set_flags(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], FLAGS, JValue::Int(int(args[1])))?;
    Ok(JValue::Null)
}
fn get_flags(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(int(get(vm, args[0], FLAGS))))
}
fn set_anti_alias(vm: &mut Vm, args: &[JValue]) -> R {
    let flags = int(get(vm, args[0], FLAGS));
    let flags = if int(args[1]) != 0 {
        flags | ANTI_ALIAS_FLAG
    } else {
        flags & !ANTI_ALIAS_FLAG
    };
    set(vm, args[0], FLAGS, JValue::Int(flags))?;
    Ok(JValue::Null)
}
fn is_anti_alias(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(int(get(vm, args[0], FLAGS)) & ANTI_ALIAS_FLAG))
}
fn set_typeface(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], TYPEFACE_SLOT, args[1])?;
    Ok(args[1])
}
fn get_typeface(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(get(vm, args[0], TYPEFACE_SLOT))
}
fn set_scale_x(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], SCALE_X, JValue::Float(float(args[1])))?;
    Ok(JValue::Null)
}
fn get_scale_x(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Float(float(get(vm, args[0], SCALE_X))))
}
fn set_skew_x(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], SKEW_X, JValue::Float(float(args[1])))?;
    Ok(JValue::Null)
}
fn get_skew_x(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Float(float(get(vm, args[0], SKEW_X))))
}
fn enum_value(vm: &mut Vm, class: &str, names: &[&str], ordinal: i32) -> R {
    let name = names[ordinal.clamp(0, names.len() as i32 - 1) as usize];
    let field = dexvm::vm::FieldRef {
        class_desc: vm.intern(class),
        name: vm.intern(name),
        ty: vm.intern(class),
    };
    vm.static_field_get(field).map_err(NatErr::Fatal)
}
const JOINS: [&str; 3] = ["MITER", "ROUND", "BEVEL"];
const CAPS: [&str; 3] = ["BUTT", "ROUND", "SQUARE"];
const ALIGNS: [&str; 3] = ["LEFT", "CENTER", "RIGHT"];
fn set_join(vm: &mut Vm, args: &[JValue]) -> R {
    let value = ordinal(vm, args[1]);
    set(vm, args[0], JOIN_SLOT, JValue::Int(value))?;
    Ok(JValue::Null)
}
fn get_join(vm: &mut Vm, args: &[JValue]) -> R {
    let value = int(get(vm, args[0], JOIN_SLOT));
    enum_value(vm, JOIN, &JOINS, value)
}
fn set_cap(vm: &mut Vm, args: &[JValue]) -> R {
    let value = ordinal(vm, args[1]);
    set(vm, args[0], CAP_SLOT, JValue::Int(value))?;
    Ok(JValue::Null)
}
fn get_cap(vm: &mut Vm, args: &[JValue]) -> R {
    let value = int(get(vm, args[0], CAP_SLOT));
    enum_value(vm, CAP, &CAPS, value)
}
fn set_align(vm: &mut Vm, args: &[JValue]) -> R {
    let value = ordinal(vm, args[1]);
    set(vm, args[0], ALIGN_SLOT, JValue::Int(value))?;
    Ok(JValue::Null)
}
fn get_align(vm: &mut Vm, args: &[JValue]) -> R {
    let value = int(get(vm, args[0], ALIGN_SLOT));
    enum_value(vm, ALIGN, &ALIGNS, value)
}
const STYLE: &str = "Landroid/graphics/Paint$Style;";
const STYLES: [&str; 3] = ["FILL", "STROKE", "FILL_AND_STROKE"];
/// `setStyle(Paint.Style)`: the interpreter's styles were int constants and
/// extensions read them as enum objects (sget-object Paint$Style.STROKE).
fn set_style(vm: &mut Vm, args: &[JValue]) -> R {
    let value = ordinal(vm, args[1]).clamp(0, 2);
    match vm.arena.objects[args[0].as_obj() as usize].native.as_mut() {
        Some(Native::Paint { style, .. }) => {
            *style = value;
            Ok(JValue::Null)
        }
        _ => Err(npe(vm)),
    }
}
/// The interpreter's getStyle always answered FILL.
fn get_style(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.payload_of(args[0]) {
        Some(Native::Paint { style, .. }) => enum_value(vm, STYLE, &STYLES, style),
        _ => Err(npe(vm)),
    }
}
fn get_stroke_width(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.payload_of(args[0]) {
        Some(Native::Paint { stroke_width, .. }) => Ok(JValue::Float(stroke_width)),
        _ => Err(npe(vm)),
    }
}
fn set_alpha(vm: &mut Vm, args: &[JValue]) -> R {
    let alpha = int(args[1]).clamp(0, 255) as u32;
    match vm.arena.objects[args[0].as_obj() as usize].native.as_mut() {
        Some(Native::Paint { color, .. }) => {
            *color = ((*color as u32 & 0x00ff_ffff) | (alpha << 24)) as i32;
            Ok(JValue::Null)
        }
        _ => Err(npe(vm)),
    }
}
fn get_alpha(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.payload_of(args[0]) {
        Some(Native::Paint { color, .. }) => Ok(JValue::Int((color as u32 >> 24) as i32)),
        _ => Err(npe(vm)),
    }
}
fn set_argb(vm: &mut Vm, args: &[JValue]) -> R {
    let [a, r, g, b] = [args[1], args[2], args[3], args[4]].map(|v| int(v).clamp(0, 255) as u32);
    match vm.arena.objects[args[0].as_obj() as usize].native.as_mut() {
        Some(Native::Paint { color, .. }) => {
            *color = ((a << 24) | (r << 16) | (g << 8) | b) as i32;
            Ok(JValue::Null)
        }
        _ => Err(npe(vm)),
    }
}

// ---- Fonts ----

struct FontData {
    bytes: Vec<u8>,
    index: u32,
}
impl FontData {
    fn font(&self) -> Option<FontRef<'_>> {
        FontRef::try_from_slice_and_index(&self.bytes, self.index).ok()
    }
}
/// The face Android would pick for Typeface.DEFAULT: a system sans-serif
/// font when one can be read, else none (text then is not drawn).
fn system_font() -> Option<&'static FontData> {
    static FONT: OnceLock<Option<FontData>> = OnceLock::new();
    FONT.get_or_init(|| {
        [
            "/System/Library/Fonts/Core/Helvetica.ttc",
            "/System/Library/Fonts/CoreUI/SFUI.ttf",
            "/System/Library/Fonts/Helvetica.ttc",
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
            "/system/fonts/Roboto-Regular.ttf",
        ]
        .iter()
        .find_map(|path| {
            let bytes = std::fs::read(path).ok().filter(|b| b.len() <= FONT_LIMIT)?;
            let data = FontData { bytes, index: 0 };
            data.font().is_some().then_some(data)
        })
    })
    .as_ref()
}
fn face_bytes(vm: &Vm, typeface: JValue) -> Option<Vec<u8>> {
    let JValue::Obj(id) = typeface else {
        return None;
    };
    let array = *vm.arena.objects.get(id as usize)?.fields.first()?;
    let JValue::Obj(array) = array else {
        return None;
    };
    match &vm.arena.objects.get(array as usize)?.native {
        Some(Native::Array(ArrayData::Byte(bytes))) => {
            Some(bytes.iter().map(|b| *b as u8).collect())
        }
        _ => None,
    }
}
enum Face {
    Own(FontData),
    System(&'static FontData),
}
impl Face {
    fn data(&self) -> &FontData {
        match self {
            Face::Own(data) => data,
            Face::System(data) => data,
        }
    }
}
fn face(vm: &mut Vm, paint: JValue) -> Result<Face, NatErr> {
    let typeface = get(vm, paint, TYPEFACE_SLOT);
    if let Some(bytes) = face_bytes(vm, typeface) {
        return Ok(Face::Own(FontData { bytes, index: 0 }));
    }
    system_font()
        .map(Face::System)
        .ok_or_else(|| unsupported(vm, "No system font to draw Typeface.DEFAULT text with"))
}
fn read_font(vm: &mut Vm, path: &str) -> Result<Vec<u8>, NatErr> {
    use dexvm::permission::{FilesystemPermission, Permission};
    // Only files the source may read (its own cache folder).
    let allowed = vm.has_permission(&Permission::Filesystem(FilesystemPermission::ReadPath(
        path.to_string(),
    )));
    let bytes = std::fs::read(path)
        .ok()
        .filter(|b| allowed && b.len() <= FONT_LIMIT);
    match bytes {
        Some(bytes) if FontRef::try_from_slice(&bytes).is_ok() => Ok(bytes),
        _ => Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/RuntimeException;",
            format!("Font asset not found {path}"),
        ))),
    }
}
fn typeface_with(vm: &mut Vm, bytes: Vec<u8>) -> R {
    let array = vm
        .alloc_native(
            "[B",
            Native::Array(ArrayData::Byte(
                bytes.into_iter().map(|b| b as i8).collect(),
            )),
        )
        .map_err(NatErr::Fatal)?;
    let face = vm
        .alloc_native(TYPEFACE, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[face.as_obj() as usize].fields = vec![array, JValue::Int(0)];
    Ok(face)
}
/// A typeface without font data of its own (the system's), with a style.
fn system_typeface(vm: &mut Vm, style: i32) -> Result<JValue, JvmError> {
    let face = vm.alloc_native(TYPEFACE, Native::Opaque)?;
    vm.arena.objects[face.as_obj() as usize].fields = vec![JValue::Null, JValue::Int(style)];
    Ok(face)
}
/// The style a typeface asks for; Android synthesizes bold and italic
/// when the font has no such face, and so does this runtime.
fn typeface_style(vm: &Vm, typeface: JValue) -> i32 {
    match typeface {
        JValue::Obj(id) => vm
            .arena
            .objects
            .get(id as usize)
            .and_then(|o| o.fields.get(1).copied())
            .map_or(0, int),
        _ => 0,
    }
}
fn typeface_get_style(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(typeface_style(vm, args[0])))
}
fn typeface_is_bold(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(
        (typeface_style(vm, args[0]) & BOLD != 0) as i32,
    ))
}
fn typeface_is_italic(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(
        (typeface_style(vm, args[0]) & ITALIC != 0) as i32,
    ))
}
/// Skia's fake bold: the outline grows by a share of the text size, 1/24
/// at 9 px down to 1/32 at 36 px and above.
fn fake_bold_width(text_size: f32) -> f32 {
    let t = ((text_size - 9.0) / 27.0).clamp(0.0, 1.0);
    text_size * (1.0 / 24.0 + (1.0 / 32.0 - 1.0 / 24.0) * t)
}
/// `Typeface.createFromFile(File)`: MangaMachina downloads the site's font
/// to a temporary file, loads it and deletes the file.
fn create_from_file(vm: &mut Vm, args: &[JValue]) -> R {
    let path = match vm.payload_of(args[0]) {
        Some(Native::File { path }) => path,
        _ => return Err(npe(vm)),
    };
    let bytes = read_font(vm, &path)?;
    typeface_with(vm, bytes)
}
fn create_from_path(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(path) = vm.str_of_jvalue(args[0]) else {
        return Err(npe(vm));
    };
    let bytes = read_font(vm, &path)?;
    typeface_with(vm, bytes)
}
/// `Typeface.create(family, style)` and `create(family, weight, italic)`:
/// the family's font (the system's for null) in that style, drawn with
/// synthetic bold and italic.
fn create_from_family(vm: &mut Vm, args: &[JValue]) -> R {
    let mut fields = match args[0] {
        JValue::Obj(id) => vm.arena.objects[id as usize].fields.clone(),
        _ => Vec::new(),
    };
    fields.resize(2, JValue::Null);
    let style = match args.get(2) {
        // create(family, weight, italic): 600 and heavier is bold.
        Some(italic) => {
            (if int(args[1]) >= 600 { BOLD } else { 0 })
                | (if int(*italic) != 0 { ITALIC } else { 0 })
        }
        None => int(args[1]) & (BOLD | ITALIC),
    };
    fields[1] = JValue::Int(style);
    let face = vm
        .alloc_native(TYPEFACE, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[face.as_obj() as usize].fields = fields;
    Ok(face)
}
fn create_from_name(vm: &mut Vm, args: &[JValue]) -> R {
    // A family name picks the system font in that style.
    system_typeface(vm, int(args[1]) & (BOLD | ITALIC)).map_err(NatErr::Fatal)
}
fn default_from_style(vm: &mut Vm, args: &[JValue]) -> R {
    system_typeface(vm, int(args[0]) & (BOLD | ITALIC)).map_err(NatErr::Fatal)
}

// ---- Text layout ----

struct Layout {
    glyphs: Vec<(GlyphId, f32)>,
    advance: f32,
    scale: f32,
}
/// Glyphs and pen positions in text units (before textScaleX).
fn layout(font: &FontRef<'_>, text: &str, size: f32) -> Layout {
    let scale = size / font.units_per_em().unwrap_or(1000.0);
    let mut pen = 0.0;
    let mut previous: Option<GlyphId> = None;
    let mut glyphs = Vec::new();
    for c in text.chars() {
        let id = font.glyph_id(c);
        if let Some(previous) = previous {
            pen += font.kern_unscaled(previous, id) * scale;
        }
        glyphs.push((id, pen));
        pen += font.h_advance_unscaled(id) * scale;
        previous = Some(id);
    }
    Layout {
        glyphs,
        advance: pen,
        scale,
    }
}
fn text_of(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    if value.is_null_ref() {
        return Err(npe(vm));
    }
    if let Some(text) = vm.str_of_jvalue(value) {
        return Ok(text);
    }
    let text = vm
        .invoke_virtual(value, "toString", "()Ljava/lang/String;")
        .map_err(NatErr::Fatal)?;
    vm.str_of_jvalue(text).ok_or_else(|| npe(vm))
}
fn chars_of(vm: &mut Vm, array: JValue, start: i32, count: i32) -> Result<String, NatErr> {
    let units = match array {
        JValue::Obj(id) => match &vm.arena.objects[id as usize].native {
            Some(Native::Array(ArrayData::Char(units))) => units.clone(),
            _ => return Err(npe(vm)),
        },
        _ => return Err(npe(vm)),
    };
    let (start, count) = (start as i64, count as i64);
    if start < 0 || count < 0 || start + count > units.len() as i64 {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/ArrayIndexOutOfBoundsException;",
            "index",
        )));
    }
    Ok(String::from_utf16_lossy(
        &units[start as usize..(start + count) as usize],
    ))
}
fn range_of(vm: &mut Vm, text: &str, start: i32, end: i32) -> Result<String, NatErr> {
    let units: Vec<u16> = text.encode_utf16().collect();
    if start < 0 || end < start || end as usize > units.len() {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IndexOutOfBoundsException;",
            format!("start {start}, end {end}, length {}", units.len()),
        )));
    }
    Ok(String::from_utf16_lossy(
        &units[start as usize..end as usize],
    ))
}
fn measure(vm: &mut Vm, paint: JValue, text: &str) -> R {
    let style = style(vm, paint)?;
    let face = face(vm, paint)?;
    let Some(font) = face.data().font() else {
        return Err(unsupported(vm, "Unreadable font"));
    };
    Ok(JValue::Float(
        layout(&font, text, style.text_size).advance * style.scale_x,
    ))
}
fn measure_text(vm: &mut Vm, args: &[JValue]) -> R {
    let text = text_of(vm, args[1])?;
    measure(vm, args[0], &text)
}
fn measure_text_range(vm: &mut Vm, args: &[JValue]) -> R {
    let text = text_of(vm, args[1])?;
    let text = range_of(vm, &text, int(args[2]), int(args[3]))?;
    measure(vm, args[0], &text)
}
fn measure_chars(vm: &mut Vm, args: &[JValue]) -> R {
    let text = chars_of(vm, args[1], int(args[2]), int(args[3]))?;
    measure(vm, args[0], &text)
}
/// Font metrics in pixels at the paint's text size (ascent is negative).
fn metrics(vm: &mut Vm, paint: JValue) -> Result<(f32, f32, f32), NatErr> {
    let style = style(vm, paint)?;
    let face = face(vm, paint)?;
    let Some(font) = face.data().font() else {
        return Err(unsupported(vm, "Unreadable font"));
    };
    let scale = style.text_size / font.units_per_em().unwrap_or(1000.0);
    Ok((
        -font.ascent_unscaled() * scale,
        -font.descent_unscaled() * scale,
        font.line_gap_unscaled() * scale,
    ))
}
fn ascent(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Float(metrics(vm, args[0])?.0))
}
fn descent(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Float(metrics(vm, args[0])?.1))
}
fn font_metrics_into(vm: &mut Vm, paint: JValue, target: JValue) -> Result<f32, NatErr> {
    let (ascent, descent, leading) = metrics(vm, paint)?;
    let id = target.as_obj();
    for (name, value) in [
        ("top", ascent),
        ("ascent", ascent),
        ("descent", descent),
        ("bottom", descent),
        ("leading", leading),
    ] {
        vm.instance_field_set(id, name, JValue::Float(value));
    }
    Ok(descent - ascent + leading)
}
fn get_font_metrics(vm: &mut Vm, args: &[JValue]) -> R {
    let class = vm.ensure_class_by_desc(METRICS).map_err(NatErr::Fatal)?;
    let id = vm.alloc_instance(class).map_err(NatErr::Fatal)?;
    font_metrics_into(vm, args[0], JValue::Obj(id))?;
    Ok(JValue::Obj(id))
}
fn get_font_metrics_into(vm: &mut Vm, args: &[JValue]) -> R {
    let spacing = font_metrics_into(vm, args[0], args[1])?;
    Ok(JValue::Float(spacing))
}
fn get_font_spacing(vm: &mut Vm, args: &[JValue]) -> R {
    let (ascent, descent, leading) = metrics(vm, args[0])?;
    Ok(JValue::Float(descent - ascent + leading))
}
/// `getTextBounds(text, start, end, rect)`: the ink box, in whole pixels,
/// relative to the origin on the baseline.
fn text_bounds(vm: &mut Vm, paint: JValue, text: &str, rect: JValue) -> R {
    let style = style(vm, paint)?;
    let face = face(vm, paint)?;
    let Some(font) = face.data().font() else {
        return Err(unsupported(vm, "Unreadable font"));
    };
    let layout = layout(&font, text, style.text_size);
    let (mut left, mut top, mut right, mut bottom) = (f32::MAX, f32::MAX, f32::MIN, f32::MIN);
    for (id, pen) in &layout.glyphs {
        if let Some(outline) = font.outline(*id) {
            let b = outline.bounds;
            left = left.min((pen + b.min.x * layout.scale) * style.scale_x);
            right = right.max((pen + b.max.x * layout.scale) * style.scale_x);
            // ab_glyph's bounds hold y_max in min.y and y_min in max.y.
            top = top.min(-b.min.y * layout.scale);
            bottom = bottom.max(-b.max.y * layout.scale);
        }
    }
    let (left, top, right, bottom) = if left > right {
        (0, 0, 0, 0)
    } else {
        (
            left.floor() as i32,
            top.floor() as i32,
            right.ceil() as i32,
            bottom.ceil() as i32,
        )
    };
    if rect.is_null_ref() {
        return Err(npe(vm));
    }
    vm.arena.objects[rect.as_obj() as usize].native = Some(Native::Rect {
        left,
        top,
        right,
        bottom,
    });
    Ok(JValue::Null)
}
fn get_text_bounds(vm: &mut Vm, args: &[JValue]) -> R {
    let text = text_of(vm, args[1])?;
    let text = range_of(vm, &text, int(args[2]), int(args[3]))?;
    text_bounds(vm, args[0], &text, args[4])
}
fn get_text_bounds_chars(vm: &mut Vm, args: &[JValue]) -> R {
    let text = chars_of(vm, args[1], int(args[2]), int(args[3]))?;
    text_bounds(vm, args[0], &text, args[4])
}

// ---- Geometry and rasterizing ----

#[derive(Clone, Copy)]
enum Segment {
    Line(Point, Point),
    Quad(Point, Point, Point),
    Cubic(Point, Point, Point, Point),
}
type Transform = [f32; 6];
fn map(t: &Transform, x: f32, y: f32) -> Point {
    point(t[0] * x + t[2] * y + t[4], t[1] * x + t[3] * y + t[5])
}
fn map_segment(t: &Transform, s: Segment) -> Segment {
    let m = |p: Point| map(t, p.x, p.y);
    match s {
        Segment::Line(a, b) => Segment::Line(m(a), m(b)),
        Segment::Quad(a, b, c) => Segment::Quad(m(a), m(b), m(c)),
        Segment::Cubic(a, b, c, d) => Segment::Cubic(m(a), m(b), m(c), m(d)),
    }
}
/// How much a transform enlarges lengths, for stroke widths.
fn stretch(t: &Transform) -> f32 {
    (t[0] * t[3] - t[1] * t[2]).abs().sqrt()
}
const KAPPA: f32 = 0.552_284_8;
/// A closed rounded rectangle, clockwise (counter-clockwise when reversed).
fn round_rect(l: f32, t: f32, r: f32, b: f32, rx: f32, ry: f32, reverse: bool) -> Vec<Segment> {
    let rx = rx.clamp(0.0, (r - l) / 2.0);
    let ry = ry.clamp(0.0, (b - t) / 2.0);
    let (kx, ky) = (rx * KAPPA, ry * KAPPA);
    let p = point;
    let mut path = vec![Segment::Line(p(l + rx, t), p(r - rx, t))];
    if rx > 0.0 && ry > 0.0 {
        path.push(Segment::Cubic(
            p(r - rx, t),
            p(r - rx + kx, t),
            p(r, t + ry - ky),
            p(r, t + ry),
        ));
    }
    path.push(Segment::Line(p(r, t + ry), p(r, b - ry)));
    if rx > 0.0 && ry > 0.0 {
        path.push(Segment::Cubic(
            p(r, b - ry),
            p(r, b - ry + ky),
            p(r - rx + kx, b),
            p(r - rx, b),
        ));
    }
    path.push(Segment::Line(p(r - rx, b), p(l + rx, b)));
    if rx > 0.0 && ry > 0.0 {
        path.push(Segment::Cubic(
            p(l + rx, b),
            p(l + rx - kx, b),
            p(l, b - ry + ky),
            p(l, b - ry),
        ));
    }
    path.push(Segment::Line(p(l, b - ry), p(l, t + ry)));
    if rx > 0.0 && ry > 0.0 {
        path.push(Segment::Cubic(
            p(l, t + ry),
            p(l, t + ry - ky),
            p(l + rx - kx, t),
            p(l + rx, t),
        ));
    }
    if reverse {
        path.reverse();
        for s in &mut path {
            *s = match *s {
                Segment::Line(a, b) => Segment::Line(b, a),
                Segment::Quad(a, b, c) => Segment::Quad(c, b, a),
                Segment::Cubic(a, b, c, d) => Segment::Cubic(d, c, b, a),
            };
        }
    }
    path
}
/// Line segments approximating a curve, finer for bigger bends.
fn flatten(segment: Segment, out: &mut Vec<(Point, Point)>) {
    let lerp = |t: f32, a: Point, b: Point| point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
    let pieces = |dev: f32| (1.0 + (3.0 * dev).sqrt().sqrt()).floor().clamp(1.0, 64.0) as usize;
    match segment {
        Segment::Line(a, b) => out.push((a, b)),
        Segment::Quad(a, b, c) => {
            let (dx, dy) = (a.x - 2.0 * b.x + c.x, a.y - 2.0 * b.y + c.y);
            let n = pieces(dx * dx + dy * dy);
            let mut previous = a;
            for i in 1..=n {
                let t = i as f32 / n as f32;
                let next = lerp(t, lerp(t, a, b), lerp(t, b, c));
                out.push((previous, next));
                previous = next;
            }
        }
        Segment::Cubic(a, b, c, d) => {
            let dev = |p: Point, q: Point, r: Point| {
                let (x, y) = (p.x - 2.0 * q.x + r.x, p.y - 2.0 * q.y + r.y);
                x * x + y * y
            };
            let n = pieces(dev(a, b, c).max(dev(b, c, d)) * 2.0);
            let mut previous = a;
            for i in 1..=n {
                let t = i as f32 / n as f32;
                let (ab, bc, cd) = (lerp(t, a, b), lerp(t, b, c), lerp(t, c, d));
                let next = lerp(t, lerp(t, ab, bc), lerp(t, bc, cd));
                out.push((previous, next));
                previous = next;
            }
        }
    }
}
/// Coverage of the shape over a box of pixels.
struct Coverage {
    x0: i64,
    y0: i64,
    width: usize,
    height: usize,
    cells: Vec<f32>,
}
/// Fills the flattened lines into `[x0, x1) × [y0, y1)`. The accumulation
/// rasterizer needs every crossing inside its row, so the parts of a line
/// left or right of the box are moved onto the box's edges, where they
/// contribute the same coverage to the pixels inside.
fn fill(lines: &[(Point, Point)], x0: i64, y0: i64, x1: i64, y1: i64) -> Coverage {
    let width = (x1 - x0).max(0) as usize;
    let height = (y1 - y0).max(0) as usize;
    let mut raster = Rasterizer::new(width + 3, height);
    let right = width as f32 + 1.0;
    let mut draw = |a: Point, b: Point| {
        let a = point((a.x - x0 as f32).clamp(0.0, right), a.y - y0 as f32);
        let b = point((b.x - x0 as f32).clamp(0.0, right), b.y - y0 as f32);
        raster.draw_line(a, b);
    };
    for &(a, b) in lines {
        // Split where the line crosses either vertical edge of the box.
        let mut cuts = vec![0.0f32, 1.0];
        for edge in [x0 as f32, x1 as f32 + 1.0] {
            if (a.x - edge) * (b.x - edge) < 0.0 {
                cuts.push((edge - a.x) / (b.x - a.x));
            }
        }
        cuts.sort_by(f32::total_cmp);
        let at = |t: f32| point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
        for pair in cuts.windows(2) {
            draw(at(pair[0]), at(pair[1]));
        }
    }
    let mut cells = vec![0.0; width * height];
    if width > 0 && height > 0 {
        raster.for_each_pixel_2d(|x, y, alpha| {
            if (x as usize) < width {
                cells[y as usize * width + x as usize] = alpha.min(1.0);
            }
        });
    }
    Coverage {
        x0,
        y0,
        width,
        height,
        cells,
    }
}
/// The largest coverage within `radius` of each pixel, with a soft edge.
fn dilate(coverage: &Coverage, radius: f32) -> Vec<f32> {
    let reach = radius.ceil() as i64 + 1;
    let mut offsets = Vec::new();
    for dy in -reach..=reach {
        for dx in -reach..=reach {
            let weight = (radius + 0.5 - ((dx * dx + dy * dy) as f32).sqrt()).clamp(0.0, 1.0);
            if weight > 0.0 {
                offsets.push((dx, dy, weight));
            }
        }
    }
    let (w, h) = (coverage.width as i64, coverage.height as i64);
    let mut out = vec![0.0f32; coverage.cells.len()];
    for y in 0..h {
        for x in 0..w {
            let mut best = 0.0f32;
            for &(dx, dy, weight) in &offsets {
                let (sx, sy) = (x + dx, y + dy);
                if sx >= 0 && sy >= 0 && sx < w && sy < h {
                    best = best.max(coverage.cells[(sy * w + sx) as usize] * weight);
                    if best >= 1.0 {
                        break;
                    }
                }
            }
            out[(y * w + x) as usize] = best;
        }
    }
    out
}
fn blend(slot: &mut u32, color: u32, coverage: f32) {
    let a = (((color >> 24) as f32) * coverage).round() as u32;
    if a == 0 {
        return;
    }
    if a >= 255 {
        *slot = color | 0xff00_0000;
        return;
    }
    let da = *slot >> 24;
    let out_a = a + (da * (255 - a) + 127) / 255;
    let mut result = out_a << 24;
    for shift in [0, 8, 16] {
        let c = (((color >> shift) & 255) * a
            + (((*slot >> shift) & 255) * da * (255 - a) + 127) / 255
            + out_a / 2)
            / out_a;
        result |= c.min(255) << shift;
    }
    *slot = result;
}
/// Draws a shape given as closed contours in canvas coordinates.
/// `stroke` is the half width in device pixels for STROKE and
/// FILL_AND_STROKE; `outline_only` keeps just the band around the edge.
fn paint_shape(
    vm: &mut Vm,
    canvas: JValue,
    contours: &[Segment],
    color: u32,
    anti_alias: bool,
    stroke: Option<(f32, bool)>,
) -> R {
    let (bitmap, transform) = match vm.payload_of(canvas) {
        Some(Native::Canvas {
            bitmap, transform, ..
        }) => (bitmap, transform),
        _ => return Err(npe(vm)),
    };
    let (bw, bh) = match &vm.arena.objects[bitmap as usize].native {
        Some(Native::Bitmap { width, height, .. }) => (i64::from(*width), i64::from(*height)),
        _ => return Err(npe(vm)),
    };
    let mut lines = Vec::new();
    for segment in contours {
        flatten(map_segment(&transform, *segment), &mut lines);
    }
    if lines.is_empty() {
        return Ok(JValue::Null);
    }
    let (mut minx, mut miny, mut maxx, mut maxy) = (f32::MAX, f32::MAX, f32::MIN, f32::MIN);
    for (a, b) in &lines {
        for p in [a, b] {
            if !p.x.is_finite() || !p.y.is_finite() {
                return Ok(JValue::Null);
            }
            minx = minx.min(p.x);
            miny = miny.min(p.y);
            maxx = maxx.max(p.x);
            maxy = maxy.max(p.y);
        }
    }
    let radius = stroke.map_or(0.0, |(r, _)| r.clamp(0.0, MAX_STROKE_RADIUS));
    let margin = radius.ceil() as i64 + 1;
    let x0 = (minx.floor() as i64 - margin).max(-margin);
    let y0 = (miny.floor() as i64 - margin).max(-margin);
    let x1 = (maxx.ceil() as i64 + margin).min(bw + margin);
    let y1 = (maxy.ceil() as i64 + margin).min(bh + margin);
    if x0 >= x1 || y0 >= y1 || x1 <= 0 || y1 <= 0 || x0 >= bw || y0 >= bh {
        return Ok(JValue::Null);
    }
    let cells = ((x1 - x0) * (y1 - y0)) as usize;
    charge(vm, cells)?;
    if stroke.is_some() {
        // Each cell looks at every offset within the stroke radius.
        let reach = (2.0 * radius + 3.0).powi(2) as usize;
        let cost = (cells.saturating_mul(reach) / 64 + 1) as i64;
        if vm.budget <= cost {
            return Err(NatErr::Fatal(JvmError::BudgetExceeded));
        }
        vm.budget -= cost;
    }
    let mut coverage = fill(&lines, x0, y0, x1, y1);
    if let Some((_, outline_only)) = stroke {
        let outer = dilate(&coverage, radius);
        if outline_only {
            let inverse = Coverage {
                cells: coverage.cells.iter().map(|c| 1.0 - c).collect(),
                ..coverage
            };
            let inner = dilate(&inverse, radius);
            coverage = Coverage {
                cells: outer
                    .iter()
                    .zip(&inner)
                    .map(|(o, i)| (o - (1.0 - i)).max(0.0))
                    .collect(),
                ..inverse
            };
        } else {
            coverage.cells = outer;
        }
    }
    let Some(Native::Bitmap { pixels, .. }) = vm.arena.objects[bitmap as usize].native.as_mut()
    else {
        unreachable!()
    };
    for y in 0..coverage.height as i64 {
        let py = coverage.y0 + y;
        if py < 0 || py >= bh {
            continue;
        }
        for x in 0..coverage.width as i64 {
            let px = coverage.x0 + x;
            if px < 0 || px >= bw {
                continue;
            }
            let mut c = coverage.cells[(y * coverage.width as i64 + x) as usize];
            if !anti_alias {
                c = if c >= 0.5 { 1.0 } else { 0.0 };
            }
            if c > 0.0 {
                blend(&mut pixels[(py * bw + px) as usize], color, c);
            }
        }
    }
    Ok(JValue::Null)
}
/// Fill and stroke a closed shape the way the paint says. `grown` and
/// `shrunk` build the shape's outline offset by a half stroke outwards and
/// inwards (None when nothing is left inside).
fn paint_closed(
    vm: &mut Vm,
    canvas: JValue,
    paint: JValue,
    shape: impl Fn(f32) -> Option<Vec<Segment>>,
) -> R {
    let style = style(vm, paint)?;
    let transform = match vm.payload_of(canvas) {
        Some(Native::Canvas { transform, .. }) => transform,
        _ => return Err(npe(vm)),
    };
    // A zero width is a hairline: one device pixel.
    let half = if style.stroke_width > 0.0 {
        style.stroke_width / 2.0
    } else {
        0.5 / stretch(&transform).max(1e-6)
    };
    match style.style {
        FILL => {
            let path = shape(0.0).unwrap_or_default();
            paint_shape(vm, canvas, &path, style.color, style.anti_alias, None)
        }
        STROKE => {
            let mut path = shape(half).unwrap_or_default();
            if let Some(inner) = shape(-half) {
                path.extend(inner);
            }
            paint_shape(vm, canvas, &path, style.color, style.anti_alias, None)
        }
        _ => {
            let path = shape(half).unwrap_or_default();
            paint_shape(vm, canvas, &path, style.color, style.anti_alias, None)
        }
    }
}
fn rect_shape(
    l: f32,
    t: f32,
    r: f32,
    b: f32,
    rx: f32,
    ry: f32,
    join: i32,
) -> impl Fn(f32) -> Option<Vec<Segment>> {
    let (l, r) = (l.min(r), l.max(r));
    let (t, b) = (t.min(b), t.max(b));
    move |offset: f32| {
        let (l, t, r, b) = (l - offset, t - offset, r + offset, b + offset);
        if offset < 0.0 && (l >= r || t >= b) {
            return None;
        }
        if l >= r || t >= b {
            return Some(Vec::new());
        }
        // Outer corners of a square box are mitered unless joins are round.
        let grow = |radius: f32| {
            if radius > 0.0 {
                (radius + offset).max(0.0)
            } else if offset > 0.0 && join == ROUND {
                offset
            } else {
                0.0
            }
        };
        Some(round_rect(l, t, r, b, grow(rx), grow(ry), offset < 0.0))
    }
}
fn rectf_values(vm: &mut Vm, rect: JValue) -> Result<[f32; 4], NatErr> {
    if rect.is_null_ref() {
        return Err(npe(vm));
    }
    let id = rect.as_obj();
    if let Some(Native::Rect {
        left,
        top,
        right,
        bottom,
    }) = vm.payload_of(rect)
    {
        return Ok([left as f32, top as f32, right as f32, bottom as f32]);
    }
    Ok(["left", "top", "right", "bottom"]
        .map(|name| vm.instance_field(id, name).map_or(0.0, float)))
}
fn draw_rect_values(vm: &mut Vm, canvas: JValue, paint: JValue, v: [f32; 4]) -> R {
    let join = int(get(vm, paint, JOIN_SLOT));
    paint_closed(
        vm,
        canvas,
        paint,
        rect_shape(v[0], v[1], v[2], v[3], 0.0, 0.0, join),
    )
}
fn draw_rect(vm: &mut Vm, args: &[JValue]) -> R {
    let values = rectf_values(vm, args[1])?;
    draw_rect_values(vm, args[0], args[2], values)
}
fn draw_rect_floats(vm: &mut Vm, args: &[JValue]) -> R {
    let values = [args[1], args[2], args[3], args[4]].map(float);
    draw_rect_values(vm, args[0], args[5], values)
}
fn draw_round_rect(vm: &mut Vm, args: &[JValue]) -> R {
    let [l, t, r, b] = rectf_values(vm, args[1])?;
    let join = int(get(vm, args[4], JOIN_SLOT));
    let shape = rect_shape(l, t, r, b, float(args[2]), float(args[3]), join);
    paint_closed(vm, args[0], args[4], shape)
}
fn draw_round_rect_floats(vm: &mut Vm, args: &[JValue]) -> R {
    let [l, t, r, b, rx, ry] = [args[1], args[2], args[3], args[4], args[5], args[6]].map(float);
    let join = int(get(vm, args[7], JOIN_SLOT));
    paint_closed(vm, args[0], args[7], rect_shape(l, t, r, b, rx, ry, join))
}
fn draw_circle(vm: &mut Vm, args: &[JValue]) -> R {
    let [cx, cy, radius] = [args[1], args[2], args[3]].map(float);
    let shape = move |offset: f32| {
        let r = radius + offset;
        if r <= 0.0 {
            return (offset >= 0.0).then(Vec::new);
        }
        Some(round_rect(
            cx - r,
            cy - r,
            cx + r,
            cy + r,
            r,
            r,
            offset < 0.0,
        ))
    };
    paint_closed(vm, args[0], args[4], shape)
}
fn draw_oval(vm: &mut Vm, args: &[JValue]) -> R {
    let [l, t, r, b] = rectf_values(vm, args[1])?;
    let shape = rect_shape(l, t, r, b, (r - l).abs() / 2.0, (b - t).abs() / 2.0, ROUND);
    paint_closed(vm, args[0], args[2], shape)
}
fn draw_text_at(vm: &mut Vm, canvas: JValue, text: &str, x: f32, y: f32, paint: JValue) -> R {
    if canvas.is_null_ref() || paint.is_null_ref() {
        return Err(npe(vm));
    }
    let style = style(vm, paint)?;
    let transform = match vm.payload_of(canvas) {
        Some(Native::Canvas { transform, .. }) => transform,
        _ => return Err(npe(vm)),
    };
    let face = face(vm, paint)?;
    let face_style = typeface_style(vm, get(vm, paint, TYPEFACE_SLOT));
    let fake_bold = face_style & BOLD != 0 || int(get(vm, paint, FLAGS)) & FAKE_BOLD_TEXT_FLAG != 0;
    let Some(font) = face.data().font() else {
        return Err(unsupported(vm, "Unreadable font"));
    };
    let layout = layout(&font, text, style.text_size);
    let width = layout.advance * style.scale_x;
    let start = match style.align {
        1 => x - width / 2.0,
        2 => x - width,
        _ => x,
    };
    // Synthetic italic leans the glyphs as Skia does.
    let lean = if face_style & ITALIC != 0 { -0.25 } else { 0.0 };
    let (s, sx, skew) = (layout.scale, style.scale_x, style.skew_x + lean);
    let mut path = Vec::new();
    for (id, pen) in &layout.glyphs {
        let Some(outline) = font.outline(*id) else {
            continue;
        };
        // Font units (y up) to canvas coordinates on the baseline.
        let place = |p: ab_glyph::Point| {
            let gy = -p.y * s;
            point(start + (pen + p.x * s) * sx + skew * gy, y + gy)
        };
        for curve in &outline.curves {
            path.push(match *curve {
                OutlineCurve::Line(a, b) => Segment::Line(place(a), place(b)),
                OutlineCurve::Quad(a, b, c) => Segment::Quad(place(a), place(b), place(c)),
                OutlineCurve::Cubic(a, b, c, d) => {
                    Segment::Cubic(place(a), place(b), place(c), place(d))
                }
            });
        }
    }
    drop(font);
    // Half the stroke in device pixels; a zero width is a hairline.
    let half = if style.stroke_width > 0.0 {
        style.stroke_width / 2.0 * stretch(&transform)
    } else {
        0.5
    };
    // Synthetic bold strokes the outline with the fill.
    let bold = if fake_bold {
        fake_bold_width(style.text_size) / 2.0 * stretch(&transform)
    } else {
        0.0
    };
    let stroke = match style.style {
        FILL if bold > 0.0 => Some((bold, false)),
        FILL => None,
        STROKE => Some((half + bold, true)),
        _ => Some((half + bold, false)),
    };
    paint_shape(vm, canvas, &path, style.color, style.anti_alias, stroke)
}
fn set_fake_bold(vm: &mut Vm, args: &[JValue]) -> R {
    let flags = int(get(vm, args[0], FLAGS));
    let flags = if int(args[1]) != 0 {
        flags | FAKE_BOLD_TEXT_FLAG
    } else {
        flags & !FAKE_BOLD_TEXT_FLAG
    };
    set(vm, args[0], FLAGS, JValue::Int(flags))?;
    Ok(JValue::Null)
}
fn is_fake_bold(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(
        (int(get(vm, args[0], FLAGS)) & FAKE_BOLD_TEXT_FLAG != 0) as i32,
    ))
}
fn draw_text(vm: &mut Vm, args: &[JValue]) -> R {
    let text = text_of(vm, args[1])?;
    draw_text_at(vm, args[0], &text, float(args[2]), float(args[3]), args[4])
}
fn draw_text_range(vm: &mut Vm, args: &[JValue]) -> R {
    let text = text_of(vm, args[1])?;
    let text = range_of(vm, &text, int(args[2]), int(args[3]))?;
    draw_text_at(vm, args[0], &text, float(args[4]), float(args[5]), args[6])
}
fn draw_text_chars(vm: &mut Vm, args: &[JValue]) -> R {
    let text = chars_of(vm, args[1], int(args[2]), int(args[3]))?;
    draw_text_at(vm, args[0], &text, float(args[4]), float(args[5]), args[6])
}

// ---- Canvas transforms ----

fn transform_mut(vm: &mut Vm, canvas: JValue) -> Result<&mut Transform, NatErr> {
    if !matches!(vm.payload_of(canvas), Some(Native::Canvas { .. })) {
        return Err(npe(vm));
    }
    match vm.arena.objects[canvas.as_obj() as usize].native.as_mut() {
        Some(Native::Canvas { transform, .. }) => Ok(transform),
        _ => unreachable!(),
    }
}
fn scale_about(t: &mut Transform, sx: f32, sy: f32, px: f32, py: f32) {
    t[4] += t[0] * px + t[2] * py;
    t[5] += t[1] * px + t[3] * py;
    t[0] *= sx;
    t[1] *= sx;
    t[2] *= sy;
    t[3] *= sy;
    t[4] -= t[0] * px + t[2] * py;
    t[5] -= t[1] * px + t[3] * py;
}
fn canvas_scale(vm: &mut Vm, args: &[JValue]) -> R {
    let (sx, sy) = (float(args[1]), float(args[2]));
    let (px, py) = if args.len() > 4 {
        (float(args[3]), float(args[4]))
    } else {
        (0.0, 0.0)
    };
    scale_about(transform_mut(vm, args[0])?, sx, sy, px, py);
    Ok(JValue::Null)
}
/// `rotate(degrees, px, py)`: Rutoki turns its text blocks about their middle.
fn canvas_rotate_about(vm: &mut Vm, args: &[JValue]) -> R {
    let (sin, cos) = float(args[1]).to_radians().sin_cos();
    let (px, py) = (float(args[2]), float(args[3]));
    let t = transform_mut(vm, args[0])?;
    let [a, b, c, d, tx, ty] = *t;
    let (x, y) = (tx + a * px + c * py, ty + b * px + d * py);
    let (a, b, c, d) = (
        a * cos + c * sin,
        b * cos + d * sin,
        c * cos - a * sin,
        d * cos - b * sin,
    );
    *t = [a, b, c, d, x - a * px - c * py, y - b * px - d * py];
    Ok(JValue::Null)
}
fn canvas_size(vm: &mut Vm, args: &[JValue], height: bool) -> R {
    let bitmap = match vm.payload_of(args[0]) {
        Some(Native::Canvas { bitmap, .. }) => bitmap,
        _ => return Ok(JValue::Int(0)),
    };
    match &vm.arena.objects[bitmap as usize].native {
        Some(Native::Bitmap {
            width, height: h, ..
        }) => Ok(JValue::Int(if height { *h } else { *width })),
        _ => Ok(JValue::Int(0)),
    }
}
fn canvas_width(vm: &mut Vm, args: &[JValue]) -> R {
    canvas_size(vm, args, false)
}
fn canvas_height(vm: &mut Vm, args: &[JValue]) -> R {
    canvas_size(vm, args, true)
}

// ---- RectF ----

const RECTF_FIELDS: [&str; 4] = ["left", "top", "right", "bottom"];
fn rectf_set(vm: &mut Vm, id: u32, values: [f32; 4]) {
    for (name, value) in RECTF_FIELDS.iter().zip(values) {
        vm.instance_field_set(id, name, JValue::Float(value));
    }
}
fn rectf_init(vm: &mut Vm, args: &[JValue]) -> R {
    let values = match args.len() {
        1 => [0.0; 4],
        2 => rectf_values(vm, args[1])?,
        _ => [args[1], args[2], args[3], args[4]].map(float),
    };
    rectf_set(vm, args[0].as_obj(), values);
    Ok(JValue::Null)
}
fn rectf_get(vm: &mut Vm, rect: JValue) -> [f32; 4] {
    RECTF_FIELDS.map(|name| vm.instance_field(rect.as_obj(), name).map_or(0.0, float))
}
fn rectf_width(vm: &mut Vm, args: &[JValue]) -> R {
    let [l, _, r, _] = rectf_get(vm, args[0]);
    Ok(JValue::Float(r - l))
}
fn rectf_height(vm: &mut Vm, args: &[JValue]) -> R {
    let [_, t, _, b] = rectf_get(vm, args[0]);
    Ok(JValue::Float(b - t))
}
fn rectf_center_x(vm: &mut Vm, args: &[JValue]) -> R {
    let [l, _, r, _] = rectf_get(vm, args[0]);
    Ok(JValue::Float((l + r) * 0.5))
}
fn rectf_center_y(vm: &mut Vm, args: &[JValue]) -> R {
    let [_, t, _, b] = rectf_get(vm, args[0]);
    Ok(JValue::Float((t + b) * 0.5))
}
fn rectf_is_empty(vm: &mut Vm, args: &[JValue]) -> R {
    let [l, t, r, b] = rectf_get(vm, args[0]);
    Ok(JValue::Int(i32::from(l >= r || t >= b)))
}
fn rectf_offset(vm: &mut Vm, args: &[JValue]) -> R {
    let [l, t, r, b] = rectf_get(vm, args[0]);
    let (dx, dy) = (float(args[1]), float(args[2]));
    rectf_set(vm, args[0].as_obj(), [l + dx, t + dy, r + dx, b + dy]);
    Ok(JValue::Null)
}
fn rectf_inset(vm: &mut Vm, args: &[JValue]) -> R {
    let [l, t, r, b] = rectf_get(vm, args[0]);
    let (dx, dy) = (float(args[1]), float(args[2]));
    rectf_set(vm, args[0].as_obj(), [l + dx, t + dy, r - dx, b - dy]);
    Ok(JValue::Null)
}

fn add_fields(vm: &mut Vm, class: &str, fields: &[(&str, &str)]) -> Result<u32, JvmError> {
    let id = vm.ensure_class_by_desc(class)?;
    let object = vm.ensure_class_by_desc("Ljava/lang/Object;")?;
    if vm.classes[id as usize].superclass.is_none() {
        vm.classes[id as usize].superclass = Some(object);
    }
    for (name, ty) in fields {
        let (name, ty) = (vm.intern(name), vm.intern(ty));
        let class = &mut vm.classes[id as usize];
        if !class.field_offsets.contains_key(&(name, ty)) {
            let offset = class.instance_fields.len() as u32;
            class.instance_fields.push((name, ty, 1));
            class.field_offsets.insert((name, ty), offset);
        }
    }
    Ok(id)
}
fn enum_values(vm: &mut Vm, class: &'static str, names: &[&str]) -> R {
    let mut values = Vec::new();
    for (ordinal, _) in names.iter().enumerate() {
        values.push(enum_value(vm, class, names, ordinal as i32)?);
    }
    let desc = format!("[{class}");
    vm.alloc_native(&desc, Native::Array(ArrayData::Obj(values)))
        .map_err(NatErr::Fatal)
}
fn join_values(vm: &mut Vm, _args: &[JValue]) -> R {
    enum_values(vm, JOIN, &JOINS)
}
fn cap_values(vm: &mut Vm, _args: &[JValue]) -> R {
    enum_values(vm, CAP, &CAPS)
}
fn align_values(vm: &mut Vm, _args: &[JValue]) -> R {
    enum_values(vm, ALIGN, &ALIGNS)
}
fn style_values(vm: &mut Vm, _args: &[JValue]) -> R {
    enum_values(vm, STYLE, &STYLES)
}
// ---- android.graphics.Color ----

const COLOR: &str = "Landroid/graphics/Color;";
const NAMED_COLORS: [(&str, u32); 23] = [
    ("black", 0xff00_0000),
    ("darkgray", 0xff44_4444),
    ("gray", 0xff88_8888),
    ("lightgray", 0xffcc_cccc),
    ("white", 0xffff_ffff),
    ("red", 0xffff_0000),
    ("green", 0xff00_ff00),
    ("blue", 0xff00_00ff),
    ("yellow", 0xffff_ff00),
    ("cyan", 0xff00_ffff),
    ("magenta", 0xffff_00ff),
    ("aqua", 0xff00_ffff),
    ("fuchsia", 0xffff_00ff),
    ("darkgrey", 0xff44_4444),
    ("grey", 0xff88_8888),
    ("lightgrey", 0xffcc_cccc),
    ("lime", 0xff00_ff00),
    ("maroon", 0xff80_0000),
    ("navy", 0xff00_0080),
    ("olive", 0xff80_8000),
    ("purple", 0xff80_0080),
    ("silver", 0xffc0_c0c0),
    ("teal", 0xff00_8080),
];
/// `Color.parseColor`: #RRGGBB, #AARRGGBB or one of Android's color names.
fn parse_color(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(text) = vm.str_of_jvalue(args[0]) else {
        return Err(npe(vm));
    };
    let value = match text.strip_prefix('#') {
        Some(hex) if (hex.len() == 6 || hex.len() == 8) && hex.is_ascii() => {
            u32::from_str_radix(hex, 16)
                .ok()
                .map(|v| if hex.len() == 6 { v | 0xff00_0000 } else { v })
        }
        Some(_) => None,
        None => {
            let name = text.to_ascii_lowercase();
            NAMED_COLORS
                .iter()
                .find(|(n, _)| *n == name)
                .map(|(_, v)| *v)
        }
    };
    match value {
        Some(v) => Ok(JValue::Int(v as i32)),
        None => Err(NatErr::Throw(vm.err_iae("Unknown color"))),
    }
}
fn color_rgb(_vm: &mut Vm, args: &[JValue]) -> R {
    let [r, g, b] = [args[0], args[1], args[2]].map(|v| int(v) as u32 & 255);
    Ok(JValue::Int((0xff00_0000 | (r << 16) | (g << 8) | b) as i32))
}
fn color_argb(_vm: &mut Vm, args: &[JValue]) -> R {
    let [a, r, g, b] = [args[0], args[1], args[2], args[3]].map(|v| int(v) as u32 & 255);
    Ok(JValue::Int(((a << 24) | (r << 16) | (g << 8) | b) as i32))
}
fn color_channel(args: &[JValue], shift: u32) -> R {
    Ok(JValue::Int(((int(args[0]) as u32 >> shift) & 255) as i32))
}
fn color_alpha(_vm: &mut Vm, args: &[JValue]) -> R {
    color_channel(args, 24)
}
fn color_red(_vm: &mut Vm, args: &[JValue]) -> R {
    color_channel(args, 16)
}
fn color_green(_vm: &mut Vm, args: &[JValue]) -> R {
    color_channel(args, 8)
}
fn color_blue(_vm: &mut Vm, args: &[JValue]) -> R {
    color_channel(args, 0)
}
fn install_color(vm: &mut Vm) -> Result<(), JvmError> {
    for (name, sig, f) in [
        (
            "parseColor",
            "(Ljava/lang/String;)I",
            parse_color as NativeFn,
        ),
        ("rgb", "(III)I", color_rgb),
        ("argb", "(IIII)I", color_argb),
        ("alpha", "(I)I", color_alpha),
        ("red", "(I)I", color_red),
        ("green", "(I)I", color_green),
        ("blue", "(I)I", color_blue),
    ] {
        vm.register_native(NativeEntry {
            class: COLOR,
            name,
            sig,
            instance: false,
            f,
        })?;
    }
    vm.ensure_class_by_desc(COLOR)?;
    for (name, value) in [
        ("BLACK", 0xff00_0000u32),
        ("DKGRAY", 0xff44_4444),
        ("GRAY", 0xff88_8888),
        ("LTGRAY", 0xffcc_cccc),
        ("WHITE", 0xffff_ffff),
        ("RED", 0xffff_0000),
        ("GREEN", 0xff00_ff00),
        ("BLUE", 0xff00_00ff),
        ("YELLOW", 0xffff_ff00),
        ("CYAN", 0xff00_ffff),
        ("MAGENTA", 0xffff_00ff),
        ("TRANSPARENT", 0),
    ] {
        super::multipart_compat::static_value(vm, COLOR, name, "I", JValue::Int(value as i32))?;
    }
    Ok(())
}

fn metrics_init(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Null)
}
fn state_string(vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(vm.alloc_string("PaintText"))
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let register = |vm: &mut Vm, class, name, sig, instance, f: NativeFn| {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })
    };
    register(
        vm,
        TEXT_STATE,
        "toString",
        "()Ljava/lang/String;",
        true,
        state_string,
    )?;
    install_color(vm)?;
    vm.ensure_class_by_desc(TEXT_STATE)?;
    // Paint.Join, Cap and Align constants.
    let enum_class = vm.ensure_class_by_desc("Ljava/lang/Enum;")?;
    for (class, names, values) in [
        (JOIN, &JOINS, join_values as NativeFn),
        (CAP, &CAPS, cap_values),
        (ALIGN, &ALIGNS, align_values),
        (STYLE, &STYLES, style_values),
    ] {
        let sig: &'static str = match class {
            JOIN => "()[Landroid/graphics/Paint$Join;",
            CAP => "()[Landroid/graphics/Paint$Cap;",
            STYLE => "()[Landroid/graphics/Paint$Style;",
            _ => "()[Landroid/graphics/Paint$Align;",
        };
        register(vm, class, "values", sig, false, values)?;
        let id = vm.ensure_class_by_desc(class)?;
        vm.classes[id as usize].superclass = Some(enum_class);
        for (ordinal, name) in names.iter().enumerate() {
            let value = vm.alloc_native(
                class,
                Native::Enum {
                    name: (*name).into(),
                    ordinal: ordinal as i32,
                },
            )?;
            super::multipart_compat::static_value(vm, class, name, class, value)?;
        }
    }
    for class in [PAINT, TEXT_PAINT] {
        for (name, sig, f) in [
            ("<init>", "(I)V", paint_new_flags as NativeFn),
            ("setFlags", "(I)V", set_flags),
            ("getFlags", "()I", get_flags),
            ("setAntiAlias", "(Z)V", set_anti_alias),
            ("isAntiAlias", "()Z", is_anti_alias),
            ("setFakeBoldText", "(Z)V", set_fake_bold),
            ("isFakeBoldText", "()Z", is_fake_bold),
            (
                "setTypeface",
                "(Landroid/graphics/Typeface;)Landroid/graphics/Typeface;",
                set_typeface,
            ),
            ("getTypeface", "()Landroid/graphics/Typeface;", get_typeface),
            ("setTextScaleX", "(F)V", set_scale_x),
            ("getTextScaleX", "()F", get_scale_x),
            ("setTextSkewX", "(F)V", set_skew_x),
            ("getTextSkewX", "()F", get_skew_x),
            (
                "setStrokeJoin",
                "(Landroid/graphics/Paint$Join;)V",
                set_join,
            ),
            ("getStrokeJoin", "()Landroid/graphics/Paint$Join;", get_join),
            ("setStrokeCap", "(Landroid/graphics/Paint$Cap;)V", set_cap),
            ("getStrokeCap", "()Landroid/graphics/Paint$Cap;", get_cap),
            (
                "setTextAlign",
                "(Landroid/graphics/Paint$Align;)V",
                set_align,
            ),
            (
                "getTextAlign",
                "()Landroid/graphics/Paint$Align;",
                get_align,
            ),
            ("setStyle", "(Landroid/graphics/Paint$Style;)V", set_style),
            ("getStyle", "()Landroid/graphics/Paint$Style;", get_style),
            ("getStrokeWidth", "()F", get_stroke_width),
            ("setAlpha", "(I)V", set_alpha),
            ("getAlpha", "()I", get_alpha),
            ("setARGB", "(IIII)V", set_argb),
            ("measureText", "(Ljava/lang/String;)F", measure_text),
            ("measureText", "(Ljava/lang/String;II)F", measure_text_range),
            (
                "measureText",
                "(Ljava/lang/CharSequence;II)F",
                measure_text_range,
            ),
            ("measureText", "([CII)F", measure_chars),
            ("ascent", "()F", ascent),
            ("descent", "()F", descent),
            ("getFontSpacing", "()F", get_font_spacing),
            (
                "getFontMetrics",
                "()Landroid/graphics/Paint$FontMetrics;",
                get_font_metrics,
            ),
            (
                "getFontMetrics",
                "(Landroid/graphics/Paint$FontMetrics;)F",
                get_font_metrics_into,
            ),
            (
                "getTextBounds",
                "(Ljava/lang/String;IILandroid/graphics/Rect;)V",
                get_text_bounds,
            ),
            (
                "getTextBounds",
                "(Ljava/lang/CharSequence;IILandroid/graphics/Rect;)V",
                get_text_bounds,
            ),
            (
                "getTextBounds",
                "([CIILandroid/graphics/Rect;)V",
                get_text_bounds_chars,
            ),
        ] {
            register(vm, class, name, sig, true, f)?;
        }
    }
    register(vm, METRICS, "<init>", "()V", true, metrics_init)?;
    add_fields(
        vm,
        METRICS,
        &[
            ("top", "F"),
            ("ascent", "F"),
            ("descent", "F"),
            ("bottom", "F"),
            ("leading", "F"),
        ],
    )?;
    for (name, sig, f) in [
        (
            "createFromFile",
            "(Ljava/io/File;)Landroid/graphics/Typeface;",
            create_from_file as NativeFn,
        ),
        (
            "createFromFile",
            "(Ljava/lang/String;)Landroid/graphics/Typeface;",
            create_from_path,
        ),
        (
            "create",
            "(Landroid/graphics/Typeface;I)Landroid/graphics/Typeface;",
            create_from_family,
        ),
        (
            "create",
            "(Landroid/graphics/Typeface;IZ)Landroid/graphics/Typeface;",
            create_from_family,
        ),
        (
            "create",
            "(Ljava/lang/String;I)Landroid/graphics/Typeface;",
            create_from_name,
        ),
        (
            "defaultFromStyle",
            "(I)Landroid/graphics/Typeface;",
            default_from_style,
        ),
    ] {
        register(vm, TYPEFACE, name, sig, false, f)?;
    }
    for (name, sig, f) in [
        ("getStyle", "()I", typeface_get_style as NativeFn),
        ("isBold", "()Z", typeface_is_bold),
        ("isItalic", "()Z", typeface_is_italic),
    ] {
        register(vm, TYPEFACE, name, sig, true, f)?;
    }
    // The system faces. MangaMachina falls back to DEFAULT_BOLD when the
    // site's font does not load.
    for (name, style) in [
        ("DEFAULT", 0),
        ("DEFAULT_BOLD", BOLD),
        ("SANS_SERIF", 0),
        ("SERIF", 0),
        ("MONOSPACE", 0),
    ] {
        let face = system_typeface(vm, style)?;
        super::multipart_compat::static_value(vm, TYPEFACE, name, TYPEFACE, face)?;
    }
    for (name, value) in [
        ("NORMAL", 0),
        ("BOLD", BOLD),
        ("ITALIC", ITALIC),
        ("BOLD_ITALIC", BOLD | ITALIC),
    ] {
        super::multipart_compat::static_value(vm, TYPEFACE, name, "I", JValue::Int(value))?;
    }
    for (name, sig, f) in [
        ("scale", "(FF)V", canvas_scale as NativeFn),
        ("scale", "(FFFF)V", canvas_scale),
        ("rotate", "(FFF)V", canvas_rotate_about),
        ("getWidth", "()I", canvas_width),
        ("getHeight", "()I", canvas_height),
        (
            "drawRect",
            "(Landroid/graphics/RectF;Landroid/graphics/Paint;)V",
            draw_rect,
        ),
        (
            "drawRect",
            "(Landroid/graphics/Rect;Landroid/graphics/Paint;)V",
            draw_rect,
        ),
        (
            "drawRect",
            "(FFFFLandroid/graphics/Paint;)V",
            draw_rect_floats,
        ),
        (
            "drawRoundRect",
            "(Landroid/graphics/RectF;FFLandroid/graphics/Paint;)V",
            draw_round_rect,
        ),
        (
            "drawRoundRect",
            "(FFFFFFLandroid/graphics/Paint;)V",
            draw_round_rect_floats,
        ),
        ("drawCircle", "(FFFLandroid/graphics/Paint;)V", draw_circle),
        (
            "drawOval",
            "(Landroid/graphics/RectF;Landroid/graphics/Paint;)V",
            draw_oval,
        ),
        (
            "drawText",
            "(Ljava/lang/String;FFLandroid/graphics/Paint;)V",
            draw_text,
        ),
        (
            "drawText",
            "(Ljava/lang/String;IIFFLandroid/graphics/Paint;)V",
            draw_text_range,
        ),
        (
            "drawText",
            "(Ljava/lang/CharSequence;IIFFLandroid/graphics/Paint;)V",
            draw_text_range,
        ),
        (
            "drawText",
            "([CIIFFLandroid/graphics/Paint;)V",
            draw_text_chars,
        ),
    ] {
        register(vm, CANVAS, name, sig, true, f)?;
    }
    for (name, sig, f) in [
        ("<init>", "()V", rectf_init as NativeFn),
        ("<init>", "(FFFF)V", rectf_init),
        ("<init>", "(Landroid/graphics/RectF;)V", rectf_init),
        ("<init>", "(Landroid/graphics/Rect;)V", rectf_init),
        ("set", "(FFFF)V", rectf_init),
        ("set", "(Landroid/graphics/RectF;)V", rectf_init),
        ("width", "()F", rectf_width),
        ("height", "()F", rectf_height),
        ("centerX", "()F", rectf_center_x),
        ("centerY", "()F", rectf_center_y),
        ("isEmpty", "()Z", rectf_is_empty),
        ("offset", "(FF)V", rectf_offset),
        ("inset", "(FF)V", rectf_inset),
    ] {
        register(vm, RECTF, name, sig, true, f)?;
    }
    add_fields(vm, RECTF, &RECTF_FIELDS.map(|name| (name, "F")))?;
    Ok(())
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;
    const RECT: &str = "Landroid/graphics/Rect;";

    /// A TrueType font with 1000 units per em: 'H' is a 500×700 box with a
    /// 600 advance, 'i' a 100×500 box with a 200 advance.
    pub(crate) fn box_font() -> Vec<u8> {
        fn be16(v: i32) -> [u8; 2] {
            (v as u16).to_be_bytes()
        }
        fn glyph(w: i32, h: i32) -> Vec<u8> {
            let mut g = Vec::new();
            for v in [1, 0, 0, w, h, 3, 0] {
                g.extend(be16(v));
            }
            g.extend([1u8; 4]);
            for dx in [0, 0, w, 0] {
                g.extend(be16(dx));
            }
            for dy in [0, h, 0, -h] {
                g.extend(be16(dy));
            }
            if g.len() % 2 == 1 {
                g.push(0);
            }
            g
        }
        let (g1, g2) = (glyph(500, 700), glyph(100, 500));
        let glyf = [g1.clone(), g2.clone()].concat();
        let mut loca = Vec::new();
        for offset in [0, 0, g1.len(), g1.len() + g2.len()] {
            loca.extend(be16(offset as i32 / 2));
        }
        let mut head = Vec::new();
        head.extend(0x0001_0000u32.to_be_bytes());
        head.extend(0x0001_0000u32.to_be_bytes());
        head.extend(0u32.to_be_bytes());
        head.extend(0x5F0F_3CF5u32.to_be_bytes());
        head.extend(be16(0));
        head.extend(be16(1000));
        head.extend([0u8; 16]);
        for v in [0, 0, 500, 700, 0, 8, 2, 0, 0] {
            head.extend(be16(v));
        }
        let mut hhea = Vec::new();
        hhea.extend(0x0001_0000u32.to_be_bytes());
        for v in [800, -200, 0, 600, 0, 0, 500, 1, 0, 0, 0, 0, 0, 0, 0, 3] {
            hhea.extend(be16(v));
        }
        let mut maxp = Vec::new();
        maxp.extend(0x0000_5000u32.to_be_bytes());
        maxp.extend(be16(3));
        let mut hmtx = Vec::new();
        for (advance, lsb) in [(500, 0), (600, 0), (200, 0)] {
            hmtx.extend(be16(advance));
            hmtx.extend(be16(lsb));
        }
        // cmap: format 4 with 'H' → 1, 'i' → 2.
        let segments = [
            (0x48, 0x48, 1 - 0x48),
            (0x69, 0x69, 2 - 0x69),
            (0xFFFF, 0xFFFF, 1),
        ];
        let mut sub = Vec::new();
        let count = segments.len() as i32;
        for v in [4, 16 + 8 * count, 0, count * 2, 4, 1, count * 2 - 4] {
            sub.extend(be16(v));
        }
        for (_, end, _) in segments {
            sub.extend(be16(end));
        }
        sub.extend(be16(0));
        for (start, _, _) in segments {
            sub.extend(be16(start));
        }
        for (_, _, delta) in segments {
            sub.extend(be16(delta));
        }
        for _ in segments {
            sub.extend(be16(0));
        }
        let mut cmap = Vec::new();
        for v in [0, 1, 3, 1] {
            cmap.extend(be16(v));
        }
        cmap.extend(12u32.to_be_bytes());
        cmap.extend(sub);
        let tables: [(&[u8; 4], Vec<u8>); 7] = [
            (b"cmap", cmap),
            (b"glyf", glyf),
            (b"head", head),
            (b"hhea", hhea),
            (b"hmtx", hmtx),
            (b"loca", loca),
            (b"maxp", maxp),
        ];
        let mut font = Vec::new();
        font.extend(0x0001_0000u32.to_be_bytes());
        for v in [tables.len() as i32, 64, 2, 48] {
            font.extend(be16(v));
        }
        let mut offset = 12 + 16 * tables.len();
        let mut body = Vec::new();
        for (tag, data) in &tables {
            font.extend(*tag);
            font.extend(0u32.to_be_bytes());
            font.extend((offset as u32).to_be_bytes());
            font.extend((data.len() as u32).to_be_bytes());
            let mut padded = data.clone();
            while padded.len() % 4 != 0 {
                padded.push(0);
            }
            offset += padded.len();
            body.extend(padded);
        }
        font.extend(body);
        font
    }

    pub(crate) fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        super::super::graphics_compat::install(&mut vm).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    fn new_bitmap(vm: &mut Vm, w: i32, h: i32) -> JValue {
        vm.alloc_native(
            "Landroid/graphics/Bitmap;",
            Native::Bitmap {
                width: w,
                height: h,
                pixels: vec![0xffff_ffff; (w * h) as usize],
            },
        )
        .unwrap()
    }
    fn new_canvas(vm: &mut Vm, bitmap: JValue) -> JValue {
        vm.alloc_native(
            CANVAS,
            Native::Canvas {
                bitmap: bitmap.as_obj(),
                transform: [1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
                stack: vec![],
            },
        )
        .unwrap()
    }
    fn paint(vm: &mut Vm, color: u32) -> JValue {
        let paint = vm.alloc_native(PAINT, Native::Opaque).unwrap();
        paint_new_flags(vm, &[paint, JValue::Int(ANTI_ALIAS_FLAG)]).unwrap();
        vm.invoke_virtual_args(paint, "setColor", "(I)V", vec![JValue::Int(color as i32)])
            .unwrap();
        paint
    }
    fn pixel(vm: &Vm, bitmap: JValue, x: i32, y: i32) -> u32 {
        match &vm.arena.objects[bitmap.as_obj() as usize].native {
            Some(Native::Bitmap { width, pixels, .. }) => pixels[(y * width + x) as usize],
            _ => unreachable!(),
        }
    }
    fn font_face(vm: &mut Vm) -> JValue {
        use dexvm::permission::{FilesystemPermission, Permission};
        // Fonts are read only from the source's own folder.
        let folder = std::env::temp_dir().join(format!("box-font-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        vm.perms
            .grant(Permission::Filesystem(FilesystemPermission::Path(
                folder.to_string_lossy().into_owned(),
            )));
        static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
        let n = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let path = folder.join(format!("face-{n}.ttf"));
        std::fs::write(&path, box_font()).unwrap();
        let file = vm
            .alloc_native(
                "Ljava/io/File;",
                Native::File {
                    path: path.to_string_lossy().into_owned(),
                },
            )
            .unwrap();
        let face = vm
            .invoke_static(
                TYPEFACE,
                "createFromFile",
                "(Ljava/io/File;)Landroid/graphics/Typeface;",
                vec![file],
            )
            .unwrap();
        std::fs::remove_file(path).unwrap();
        face
    }
    fn call(vm: &mut Vm, object: JValue, name: &str, sig: &str, args: Vec<JValue>) -> JValue {
        vm.invoke_virtual_args(object, name, sig, args).unwrap()
    }

    #[test]
    fn text_is_measured_and_drawn_in_a_font_loaded_from_a_file() {
        let mut vm = vm();
        let face = font_face(&mut vm);
        let paint = paint(&mut vm, 0xff00_0000);
        let set_face = "(Landroid/graphics/Typeface;)Landroid/graphics/Typeface;";
        assert_eq!(
            call(&mut vm, paint, "setTypeface", set_face, vec![face]),
            face
        );
        call(
            &mut vm,
            paint,
            "setTextSize",
            "(F)V",
            vec![JValue::Float(100.0)],
        );
        let text = vm.alloc_string("HiH");
        let measure = |vm: &mut Vm| {
            float(call(
                vm,
                paint,
                "measureText",
                "(Ljava/lang/String;)F",
                vec![text],
            ))
        };
        assert_eq!(measure(&mut vm), 140.0);
        call(
            &mut vm,
            paint,
            "setTextScaleX",
            "(F)V",
            vec![JValue::Float(0.5)],
        );
        assert_eq!(measure(&mut vm), 70.0);
        call(
            &mut vm,
            paint,
            "setTextScaleX",
            "(F)V",
            vec![JValue::Float(1.0)],
        );
        // 'H' at (10, 80): a box from x 10 to 60 and y 10 to 80.
        let target = new_bitmap(&mut vm, 100, 100);
        let canvas = new_canvas(&mut vm, target);
        let h = vm.alloc_string("H");
        let draw = "(Ljava/lang/String;FFLandroid/graphics/Paint;)V";
        let at = |x: f32, y: f32| vec![h, JValue::Float(x), JValue::Float(y), paint];
        call(&mut vm, canvas, "drawText", draw, at(10.0, 80.0));
        assert_eq!(pixel(&vm, target, 35, 45), 0xff00_0000);
        assert_eq!(pixel(&vm, target, 10, 10), 0xff00_0000);
        assert_eq!(pixel(&vm, target, 59, 79), 0xff00_0000);
        for (x, y) in [(9, 45), (60, 45), (35, 9), (35, 80)] {
            assert_eq!(pixel(&vm, target, x, y), 0xffff_ffff, "{x},{y}");
        }
        // Under Canvas.scale the glyph grows with the canvas.
        let large = new_bitmap(&mut vm, 200, 200);
        let scaled = new_canvas(&mut vm, large);
        call(
            &mut vm,
            scaled,
            "scale",
            "(FF)V",
            vec![JValue::Float(2.0), JValue::Float(2.0)],
        );
        call(&mut vm, scaled, "drawText", draw, at(10.0, 80.0));
        assert_eq!(pixel(&vm, large, 21, 21), 0xff00_0000);
        assert_eq!(pixel(&vm, large, 118, 158), 0xff00_0000);
        assert_eq!(pixel(&vm, large, 121, 100), 0xffff_ffff);
        // A turn about a point leaves that point where it was.
        let turned = new_bitmap(&mut vm, 100, 100);
        let turning = new_canvas(&mut vm, turned);
        let about = [90.0, 50.0, 50.0].map(JValue::Float).to_vec();
        call(&mut vm, turning, "rotate", "(FFF)V", about);
        call(&mut vm, turning, "drawText", draw, at(10.0, 80.0));
        // (x, y) lands on (100 - y, x): the letter lies on its side.
        assert_eq!(pixel(&vm, turned, 85, 30), 0xff00_0000);
        assert_eq!(pixel(&vm, turned, 12, 50), 0xffff_ffff);
        // Centered text starts half its width to the left.
        let center = enum_value(&mut vm, ALIGN, &ALIGNS, 1).unwrap();
        call(
            &mut vm,
            paint,
            "setTextAlign",
            "(Landroid/graphics/Paint$Align;)V",
            vec![center],
        );
        let other = new_bitmap(&mut vm, 100, 100);
        let centered = new_canvas(&mut vm, other);
        call(&mut vm, centered, "drawText", draw, at(50.0, 80.0));
        assert_eq!(pixel(&vm, other, 21, 45), 0xff00_0000);
        assert_eq!(pixel(&vm, other, 19, 45), 0xffff_ffff);
        // Text bounds: the ink box relative to the baseline origin.
        let rect = vm.alloc_native(RECT, Native::Opaque).unwrap();
        let bounds = "(Ljava/lang/String;IILandroid/graphics/Rect;)V";
        call(
            &mut vm,
            paint,
            "getTextBounds",
            bounds,
            vec![h, JValue::Int(0), JValue::Int(1), rect],
        );
        assert!(
            matches!(
                vm.payload_of(rect),
                Some(Native::Rect {
                    left: 0,
                    top: -70,
                    right: 50,
                    bottom: 0
                })
            ),
            "{:?}",
            match vm.payload_of(rect) {
                Some(Native::Rect {
                    left,
                    top,
                    right,
                    bottom,
                }) => Some((left, top, right, bottom)),
                _ => None,
            }
        );
    }

    #[test]
    fn system_faces_exist_and_bold_is_synthesized() {
        let mut vm = vm();
        let face_static = |vm: &mut Vm, name: &str| {
            let owner = vm.ensure_class_by_desc(TYPEFACE).unwrap();
            let key = (vm.intern(name), vm.intern(TYPEFACE));
            let (_, offset) = vm.classes[owner as usize].static_fields[&key];
            vm.classes[owner as usize].statics[offset as usize]
        };
        let bold = face_static(&mut vm, "DEFAULT_BOLD");
        assert_eq!(
            call(&mut vm, bold, "getStyle", "()I", vec![]),
            JValue::Int(1)
        );
        assert_eq!(call(&mut vm, bold, "isBold", "()Z", vec![]), JValue::Int(1));
        let plain = face_static(&mut vm, "DEFAULT");
        assert_eq!(
            call(&mut vm, plain, "isBold", "()Z", vec![]),
            JValue::Int(0)
        );
        assert!(face_bytes(&vm, bold).is_none(), "the system font draws it");
        // create(face, BOLD) keeps the face's font and draws it bolder: the
        // box glyph grows by half of 1/32 of 100 px on each side.
        let face = font_face(&mut vm);
        let made = vm
            .invoke_static(
                TYPEFACE,
                "create",
                "(Landroid/graphics/Typeface;I)Landroid/graphics/Typeface;",
                vec![face, JValue::Int(1)],
            )
            .unwrap();
        assert!(face_bytes(&vm, made).is_some());
        let paint = paint(&mut vm, 0xff00_0000);
        let set_face = "(Landroid/graphics/Typeface;)Landroid/graphics/Typeface;";
        call(&mut vm, paint, "setTypeface", set_face, vec![made]);
        call(
            &mut vm,
            paint,
            "setTextSize",
            "(F)V",
            vec![JValue::Float(100.0)],
        );
        let target = new_bitmap(&mut vm, 100, 100);
        let canvas = new_canvas(&mut vm, target);
        let h = vm.alloc_string("H");
        let draw = "(Ljava/lang/String;FFLandroid/graphics/Paint;)V";
        call(
            &mut vm,
            canvas,
            "drawText",
            draw,
            vec![h, JValue::Float(10.0), JValue::Float(80.0), paint],
        );
        for (x, y) in [(9, 45), (60, 45), (35, 9), (35, 80)] {
            assert_eq!(pixel(&vm, target, x, y), 0xff00_0000, "{x},{y}");
        }
        for (x, y) in [(7, 45), (62, 45)] {
            assert_eq!(pixel(&vm, target, x, y), 0xffff_ffff, "{x},{y}");
        }
    }

    #[test]
    fn outlined_text_draws_a_band_around_each_glyph() {
        let mut vm = vm();
        let face = font_face(&mut vm);
        let stroke = paint(&mut vm, 0xff00_00ff);
        let set_face = "(Landroid/graphics/Typeface;)Landroid/graphics/Typeface;";
        call(&mut vm, stroke, "setTypeface", set_face, vec![face]);
        call(
            &mut vm,
            stroke,
            "setTextSize",
            "(F)V",
            vec![JValue::Float(100.0)],
        );
        call(
            &mut vm,
            stroke,
            "setStyle",
            "(Landroid/graphics/Paint$Style;)V",
            vec![JValue::Int(STROKE)],
        );
        call(
            &mut vm,
            stroke,
            "setStrokeWidth",
            "(F)V",
            vec![JValue::Float(6.0)],
        );
        // MangaMachina copies the paint for the outline: the copy keeps the face.
        let fill = vm.alloc_native(PAINT, Native::Opaque).unwrap();
        super::super::graphics_compat::paint_copy(&mut vm, &[fill, stroke]).unwrap();
        assert_ne!(state_of(&vm, fill), state_of(&vm, stroke));
        call(
            &mut vm,
            fill,
            "setStyle",
            "(Landroid/graphics/Paint$Style;)V",
            vec![JValue::Int(FILL)],
        );
        call(
            &mut vm,
            fill,
            "setColor",
            "(I)V",
            vec![JValue::Int(0xff00_0000_u32 as i32)],
        );
        call(
            &mut vm,
            fill,
            "setTextScaleX",
            "(F)V",
            vec![JValue::Float(1.0)],
        );
        assert_eq!(
            float(call(&mut vm, stroke, "getTextScaleX", "()F", vec![])),
            1.0
        );
        let target = new_bitmap(&mut vm, 100, 100);
        let canvas = new_canvas(&mut vm, target);
        let h = vm.alloc_string("H");
        let draw = "(Ljava/lang/String;FFLandroid/graphics/Paint;)V";
        call(
            &mut vm,
            canvas,
            "drawText",
            draw,
            vec![h, JValue::Float(10.0), JValue::Float(80.0), stroke],
        );
        // The band reaches 3px out from the edge and 3px in; the middle stays.
        assert_eq!(pixel(&vm, target, 61, 45), 0xff00_00ff);
        assert_eq!(pixel(&vm, target, 58, 45), 0xff00_00ff);
        assert_eq!(pixel(&vm, target, 35, 45), 0xffff_ffff);
        assert_eq!(pixel(&vm, target, 66, 45), 0xffff_ffff);
        call(
            &mut vm,
            canvas,
            "drawText",
            draw,
            vec![h, JValue::Float(10.0), JValue::Float(80.0), fill],
        );
        assert_eq!(pixel(&vm, target, 61, 45), 0xff00_00ff);
        assert_eq!(pixel(&vm, target, 58, 45), 0xff00_0000);
        assert_eq!(pixel(&vm, target, 35, 45), 0xff00_0000);
    }

    #[test]
    fn rounded_boxes_fill_and_stroke_through_the_canvas_transform() {
        let mut vm = vm();
        let target = new_bitmap(&mut vm, 100, 100);
        let canvas = new_canvas(&mut vm, target);
        call(
            &mut vm,
            canvas,
            "scale",
            "(FF)V",
            vec![JValue::Float(2.0), JValue::Float(2.0)],
        );
        let class = vm.ensure_class_by_desc(RECTF).unwrap();
        let rect = JValue::Obj(vm.alloc_instance(class).unwrap());
        let floats = [5.0, 5.0, 45.0, 25.0].map(JValue::Float).to_vec();
        call(&mut vm, rect, "<init>", "(FFFF)V", floats);
        assert_eq!(float(call(&mut vm, rect, "width", "()F", vec![])), 40.0);
        assert_eq!(
            vm.instance_field(rect.as_obj(), "right"),
            Some(JValue::Float(45.0))
        );
        let red = paint(&mut vm, 0xffff_0000);
        let round = "(Landroid/graphics/RectF;FFLandroid/graphics/Paint;)V";
        let radii = |p| vec![rect, JValue::Float(5.0), JValue::Float(5.0), p];
        call(&mut vm, canvas, "drawRoundRect", round, radii(red));
        // Device box is 10..90 × 10..50; corners are cut by the 10px radius.
        assert_eq!(pixel(&vm, target, 50, 30), 0xffff_0000);
        assert_eq!(pixel(&vm, target, 11, 30), 0xffff_0000);
        assert_eq!(pixel(&vm, target, 11, 11), 0xffff_ffff);
        assert_eq!(pixel(&vm, target, 50, 52), 0xffff_ffff);
        let blue = paint(&mut vm, 0xff00_00ff);
        call(
            &mut vm,
            blue,
            "setStyle",
            "(Landroid/graphics/Paint$Style;)V",
            vec![JValue::Int(STROKE)],
        );
        call(
            &mut vm,
            blue,
            "setStrokeWidth",
            "(F)V",
            vec![JValue::Float(2.0)],
        );
        call(&mut vm, canvas, "drawRoundRect", round, radii(blue));
        // A 2-unit stroke is 4 device pixels centered on the edge at y=10.
        for y in [8, 9, 10, 11] {
            assert_eq!(pixel(&vm, target, 50, y), 0xff00_00ff, "{y}");
        }
        assert_eq!(pixel(&vm, target, 50, 7), 0xffff_ffff);
        assert_eq!(pixel(&vm, target, 50, 12), 0xffff_0000);
        // Shapes that run off the bitmap are clipped, not wrapped.
        let wide = [-50.0, 40.0, 150.0, 45.0].map(JValue::Float).to_vec();
        call(&mut vm, rect, "set", "(FFFF)V", wide);
        call(
            &mut vm,
            canvas,
            "drawRect",
            "(Landroid/graphics/RectF;Landroid/graphics/Paint;)V",
            vec![rect, red],
        );
        assert_eq!(pixel(&vm, target, 0, 85), 0xffff_0000);
        assert_eq!(pixel(&vm, target, 99, 85), 0xffff_0000);
        assert_eq!(pixel(&vm, target, 50, 79), 0xffff_ffff);
        assert_eq!(pixel(&vm, target, 50, 91), 0xffff_ffff);
    }

    #[test]
    fn colors_parse_like_android() {
        let mut vm = vm();
        let mut parse = |text: &str| {
            let text = vm.alloc_string(text);
            vm.invoke_static(COLOR, "parseColor", "(Ljava/lang/String;)I", vec![text])
                .map(|v| int(v) as u32)
                .ok()
        };
        assert_eq!(parse("#ff0000"), Some(0xffff_0000));
        assert_eq!(parse("#80123456"), Some(0x8012_3456));
        assert_eq!(parse("Teal"), Some(0xff00_8080));
        assert_eq!(parse("#fff"), None);
        assert_eq!(parse("chartreuse"), None);
        let rgb = vm
            .invoke_static(
                COLOR,
                "rgb",
                "(III)I",
                vec![JValue::Int(1), JValue::Int(2), JValue::Int(3)],
            )
            .unwrap();
        assert_eq!(int(rgb) as u32, 0xff01_0203);
    }

    #[test]
    fn join_and_align_constants_are_enums_and_paints_report_them() {
        let mut vm = vm();
        let round = enum_value(&mut vm, JOIN, &JOINS, 1).unwrap();
        assert!(
            matches!(vm.payload_of(round), Some(Native::Enum { name, ordinal: 1 }) if name == "ROUND")
        );
        let paint = paint(&mut vm, 0xff00_0000);
        call(
            &mut vm,
            paint,
            "setStrokeJoin",
            "(Landroid/graphics/Paint$Join;)V",
            vec![round],
        );
        assert_eq!(
            call(
                &mut vm,
                paint,
                "getStrokeJoin",
                "()Landroid/graphics/Paint$Join;",
                vec![]
            ),
            round
        );
        assert_eq!(
            call(&mut vm, paint, "isAntiAlias", "()Z", vec![]),
            JValue::Int(1)
        );
        call(
            &mut vm,
            paint,
            "setStyle",
            "(Landroid/graphics/Paint$Style;)V",
            vec![JValue::Int(STROKE)],
        );
        let style = call(
            &mut vm,
            paint,
            "getStyle",
            "()Landroid/graphics/Paint$Style;",
            vec![],
        );
        assert!(
            matches!(vm.payload_of(style), Some(Native::Enum { name, ordinal: 1 }) if name == "STROKE")
        );
        // Extensions pass the enum constant itself.
        let fill = enum_value(&mut vm, STYLE, &STYLES, 0).unwrap();
        call(
            &mut vm,
            paint,
            "setStyle",
            "(Landroid/graphics/Paint$Style;)V",
            vec![fill],
        );
        assert!(matches!(
            vm.payload_of(paint),
            Some(Native::Paint { style: 0, .. })
        ));
        // A color filter replaces its values and keeps the text state.
        let state = state_of(&vm, paint).unwrap();
        let fields = keep_text_state(&vm, paint, vec![JValue::Float(1.0); 20]);
        assert_eq!(fields.len(), 21);
        assert_eq!(fields[20], JValue::Obj(state));
    }
}
