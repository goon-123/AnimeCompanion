//! Real, bounded bitmap codecs and rectangular canvas copies.
//! Extension-owned image transformations continue to execute in DEX bytecode.
use super::image_io_compat::{read_stream, write_stream, BYTE_LIMIT};
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, Native};
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;
use image::{ExtendedColorType, ImageDecoder, ImageEncoder, ImageReader};
use std::io::{Cursor, Write};

type R = Result<JValue, NatErr>;
const BITMAP: &str = "Landroid/graphics/Bitmap;";
const PIXEL_LIMIT: usize = 16_000_000;
const LIVE_PIXEL_LIMIT: usize = 32_000_000;
fn config(vm: &mut Vm, value: JValue) -> Result<(), NatErr> {
    if value.is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    match vm.payload_of(value) {
        Some(Native::Enum { name, .. }) if name == "ARGB_8888" || name == "ARGB_4444" => Ok(()),
        _ => Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/UnsupportedOperationException;",
            "Only ARGB_8888 bitmap storage is implemented",
        ))),
    }
}

fn charge(vm: &mut Vm, pixels: usize) -> Result<(), NatErr> {
    let cost = (pixels / 16 + 1) as i64;
    if pixels > PIXEL_LIMIT || vm.budget <= cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}
fn size(vm: &mut Vm, width: i32, height: i32) -> Result<usize, NatErr> {
    if width <= 0 || height <= 0 {
        return Err(NatErr::Throw(
            vm.err_iae("Bitmap dimensions must be positive"),
        ));
    }
    let count = (width as usize)
        .checked_mul(height as usize)
        .ok_or(NatErr::Fatal(JvmError::BudgetExceeded))?;
    if count > PIXEL_LIMIT {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    Ok(count)
}
fn dimensions(vm: &mut Vm, bitmap: JValue) -> Result<(i32, i32), NatErr> {
    match bitmap {
        JValue::Obj(id) => match vm.arena.objects[id as usize].native.as_ref() {
            Some(Native::Bitmap { width, height, .. }) => Ok((*width, *height)),
            _ => Err(NatErr::Throw(vm.err_iae("Expected bitmap"))),
        },
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
fn usable(vm: &mut Vm, bitmap: JValue) -> Result<(i32, i32), NatErr> {
    let (width, height) = dimensions(vm, bitmap)?;
    let count = size(vm, width, height)?;
    if !matches!(&vm.arena.objects[bitmap.as_obj() as usize].native,Some(Native::Bitmap{pixels,..}) if pixels.len()==count)
    {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IllegalStateException;",
            "Bitmap has been recycled",
        )));
    }
    Ok((width, height))
}
fn reserve(vm: &mut Vm, count: usize) -> Result<(), NatErr> {
    let live: usize = vm
        .arena
        .objects
        .iter()
        .filter_map(|o| match &o.native {
            Some(Native::Bitmap { pixels, .. }) => Some(pixels.len()),
            _ => None,
        })
        .sum();
    if live.saturating_add(count) > LIVE_PIXEL_LIMIT {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    charge(vm, count)
}
fn allocate(vm: &mut Vm, width: i32, height: i32, pixels: Vec<u32>) -> R {
    vm.alloc_native(
        BITMAP,
        Native::Bitmap {
            width,
            height,
            pixels,
        },
    )
    .map_err(NatErr::Fatal)
}
fn create(vm: &mut Vm, args: &[JValue]) -> R {
    config(vm, args[2])?;
    let (w, h) = (args[0].as_int(), args[1].as_int());
    let n = size(vm, w, h)?;
    reserve(vm, n)?;
    allocate(vm, w, h, vec![0; n])
}
fn width(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(dimensions(vm, args[0])?.0))
}
fn height(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(dimensions(vm, args[0])?.1))
}
fn recycle(vm: &mut Vm, args: &[JValue]) -> R {
    dimensions(vm, args[0])?;
    if let Some(Native::Bitmap { pixels, .. }) =
        &mut vm.arena.objects[args[0].as_obj() as usize].native
    {
        *pixels = Vec::new();
    }
    Ok(JValue::Null)
}
fn recycled(vm: &mut Vm, args: &[JValue]) -> R {
    dimensions(vm, args[0])?;
    Ok(JValue::Int(i32::from(
        matches!(&vm.arena.objects[args[0].as_obj() as usize].native,Some(Native::Bitmap{pixels,..}) if pixels.is_empty()),
    )))
}
fn get_pixel(vm: &mut Vm, args: &[JValue]) -> R {
    let (w, h) = usable(vm, args[0])?;
    let (x, y) = (args[1].as_int(), args[2].as_int());
    if x < 0 || y < 0 || x >= w || y >= h {
        return Err(NatErr::Throw(vm.err_iae("Pixel outside bitmap")));
    }
    match &vm.arena.objects[args[0].as_obj() as usize].native {
        Some(Native::Bitmap { pixels, .. }) => Ok(JValue::Int(
            pixels[y as usize * w as usize + x as usize] as i32,
        )),
        _ => unreachable!(),
    }
}
fn transfer_pixels(vm: &mut Vm, args: &[JValue], write: bool) -> R {
    let (bw, bh) = usable(vm, args[0])?;
    let (offset, stride, x, y, w, h) = (
        i64::from(args[2].as_int()),
        i64::from(args[3].as_int()),
        i64::from(args[4].as_int()),
        i64::from(args[5].as_int()),
        i64::from(args[6].as_int()),
        i64::from(args[7].as_int()),
    );
    if x < 0
        || y < 0
        || w < 0
        || h < 0
        || x + w > i64::from(bw)
        || y + h > i64::from(bh)
        || stride.abs() < w
    {
        return Err(NatErr::Throw(
            vm.err_iae("Pixel region or stride out of bounds"),
        ));
    }
    if w == 0 || h == 0 {
        return Ok(JValue::Null);
    }
    let array_len = match args[1] {
        JValue::Obj(id) => match &vm.arena.objects[id as usize].native {
            Some(Native::Array(ArrayData::Int(values))) => values.len(),
            _ => return Err(NatErr::Throw(vm.err_npe())),
        },
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    let last = offset + (h - 1) * stride;
    if offset.min(last) < 0 || offset.max(last) + w > array_len as i64 {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/ArrayIndexOutOfBoundsException;",
            "Pixel array range out of bounds",
        )));
    }
    charge(vm, (w * h) as usize)?;
    let mut region = Vec::with_capacity((w * h) as usize);
    if write {
        let Some(Native::Array(ArrayData::Int(values))) =
            &vm.arena.objects[args[1].as_obj() as usize].native
        else {
            unreachable!()
        };
        for row in 0..h {
            let start = (offset + row * stride) as usize;
            region.extend_from_slice(&values[start..start + w as usize]);
        }
        let Some(Native::Bitmap { pixels, .. }) =
            &mut vm.arena.objects[args[0].as_obj() as usize].native
        else {
            unreachable!()
        };
        for row in 0..h {
            for col in 0..w {
                pixels[((y + row) * i64::from(bw) + x + col) as usize] =
                    region[(row * w + col) as usize] as u32;
            }
        }
    } else {
        let Some(Native::Bitmap { pixels, .. }) =
            &vm.arena.objects[args[0].as_obj() as usize].native
        else {
            unreachable!()
        };
        for row in 0..h {
            let start = ((y + row) * i64::from(bw) + x) as usize;
            region.extend(pixels[start..start + w as usize].iter().map(|p| *p as i32));
        }
        let Some(Native::Array(ArrayData::Int(values))) =
            &mut vm.arena.objects[args[1].as_obj() as usize].native
        else {
            unreachable!()
        };
        for row in 0..h {
            let start = (offset + row * stride) as usize;
            values[start..start + w as usize]
                .copy_from_slice(&region[(row * w) as usize..((row + 1) * w) as usize]);
        }
    }
    Ok(JValue::Null)
}
fn get_pixels(vm: &mut Vm, args: &[JValue]) -> R {
    transfer_pixels(vm, args, false)
}
fn set_pixels(vm: &mut Vm, args: &[JValue]) -> R {
    transfer_pixels(vm, args, true)
}
fn erase(vm: &mut Vm, args: &[JValue]) -> R {
    let (w, h) = usable(vm, args[0])?;
    charge(vm, w as usize * h as usize)?;
    if let Some(Native::Bitmap { pixels, .. }) =
        &mut vm.arena.objects[args[0].as_obj() as usize].native
    {
        pixels.fill(args[1].as_int() as u32);
    }
    Ok(JValue::Null)
}
fn copy(vm: &mut Vm, args: &[JValue]) -> R {
    let (w, h) = usable(vm, args[0])?;
    config(vm, args[1])?;
    reserve(vm, w as usize * h as usize)?;
    let Some(Native::Bitmap { pixels, .. }) = &vm.arena.objects[args[0].as_obj() as usize].native
    else {
        unreachable!()
    };
    let pixels = pixels.clone();
    allocate(vm, w, h, pixels)
}
fn crop(vm: &mut Vm, args: &[JValue]) -> R {
    let (w, h) = usable(vm, args[0])?;
    let (x, y, cw, ch) = (
        args[1].as_int(),
        args[2].as_int(),
        args[3].as_int(),
        args[4].as_int(),
    );
    let n = size(vm, cw, ch)?;
    if x < 0
        || y < 0
        || i64::from(x) + i64::from(cw) > i64::from(w)
        || i64::from(y) + i64::from(ch) > i64::from(h)
    {
        return Err(NatErr::Throw(vm.err_iae("Crop outside bitmap")));
    }
    reserve(vm, n)?;
    let Some(Native::Bitmap { pixels, .. }) = &vm.arena.objects[args[0].as_obj() as usize].native
    else {
        unreachable!()
    };
    let mut result = Vec::with_capacity(n);
    for row in y..y + ch {
        let start = row as usize * w as usize + x as usize;
        result.extend_from_slice(&pixels[start..start + cw as usize]);
    }
    allocate(vm, cw, ch, result)
}

fn decode(vm: &mut Vm, bytes: &[u8]) -> R {
    if bytes.len() > BYTE_LIMIT {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    let mut reader = match ImageReader::new(Cursor::new(bytes)).with_guessed_format() {
        Ok(r) => r,
        Err(_) => return Ok(JValue::Null),
    };
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(65_536);
    limits.max_image_height = Some(65_536);
    limits.max_alloc = Some(128_000_000);
    reader.limits(limits);
    let decoder = match reader.into_decoder() {
        Ok(d) => d,
        Err(image::ImageError::Limits(_)) => return Err(NatErr::Fatal(JvmError::BudgetExceeded)),
        Err(_) => return Ok(JValue::Null),
    };
    let (w, h) = decoder.dimensions();
    let count = size(vm, w as i32, h as i32)?;
    reserve(vm, count)?;
    let image = match image::DynamicImage::from_decoder(decoder) {
        Ok(i) => i,
        Err(image::ImageError::Limits(_)) => return Err(NatErr::Fatal(JvmError::BudgetExceeded)),
        Err(_) => return Ok(JValue::Null),
    };
    let pixels = image
        .to_rgba8()
        .pixels()
        .map(|p| u32::from_be_bytes([p[3], p[0], p[1], p[2]]))
        .collect();
    allocate(vm, w as i32, h as i32, pixels)
}
fn decode_stream(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Ok(JValue::Null);
    }
    let bytes = read_stream(vm, args[0])?;
    decode_with(vm, &bytes, args.get(2).copied().unwrap_or(JValue::Null))
}
const OPTIONS: &str = "Landroid/graphics/BitmapFactory$Options;";
/// BitmapFactory.Options' public fields (MangaMachina sets inMutable).
const OPTION_FIELDS: [(&str, &str); 19] = [
    ("inJustDecodeBounds", "Z"),
    ("inSampleSize", "I"),
    ("inMutable", "Z"),
    ("inPreferredConfig", "Landroid/graphics/Bitmap$Config;"),
    ("inScaled", "Z"),
    ("inDensity", "I"),
    ("inTargetDensity", "I"),
    ("inScreenDensity", "I"),
    ("inDither", "Z"),
    ("inPremultiplied", "Z"),
    ("inPurgeable", "Z"),
    ("inInputShareable", "Z"),
    ("inPreferQualityOverSpeed", "Z"),
    ("inTempStorage", "[B"),
    ("inBitmap", "Landroid/graphics/Bitmap;"),
    ("outWidth", "I"),
    ("outHeight", "I"),
    ("outMimeType", "Ljava/lang/String;"),
    ("outConfig", "Landroid/graphics/Bitmap$Config;"),
];
/// `new BitmapFactory.Options()`: Android's defaults scale and premultiply.
fn options_init(vm: &mut Vm, args: &[JValue]) -> R {
    let id = args[0].as_obj();
    for name in ["inScaled", "inPremultiplied"] {
        vm.instance_field_set(id, name, JValue::Int(1));
    }
    Ok(JValue::Null)
}
fn option(vm: &Vm, options: JValue, name: &str) -> i32 {
    match vm.instance_field(options.as_obj(), name) {
        Some(JValue::Int(v)) => v,
        _ => 0,
    }
}
fn mime_type(bytes: &[u8]) -> Option<&'static str> {
    let reader = ImageReader::new(Cursor::new(bytes))
        .with_guessed_format()
        .ok()?;
    Some(match reader.format()? {
        image::ImageFormat::Png => "image/png",
        image::ImageFormat::Jpeg => "image/jpeg",
        image::ImageFormat::WebP => "image/webp",
        image::ImageFormat::Gif => "image/gif",
        _ => return None,
    })
}
/// Decodes with Options: only the size for inJustDecodeBounds, and every
/// inSampleSize-th pixel (a power of two, averaged) for smaller bitmaps.
fn decode_with(vm: &mut Vm, bytes: &[u8], options: JValue) -> R {
    if options.is_null_ref() {
        return decode(vm, bytes);
    }
    let id = options.as_obj();
    let mime = mime_type(bytes).map_or(JValue::Null, |m| vm.alloc_string(m));
    vm.instance_field_set(id, "outMimeType", mime);
    if option(vm, options, "inJustDecodeBounds") != 0 {
        let size = ImageReader::new(Cursor::new(bytes))
            .with_guessed_format()
            .ok()
            .and_then(|reader| reader.into_dimensions().ok());
        let (w, h) = size.map_or((-1, -1), |(w, h)| (w as i32, h as i32));
        vm.instance_field_set(id, "outWidth", JValue::Int(w));
        vm.instance_field_set(id, "outHeight", JValue::Int(h));
        return Ok(JValue::Null);
    }
    let bitmap = decode(vm, bytes)?;
    if bitmap.is_null_ref() {
        vm.instance_field_set(id, "outWidth", JValue::Int(-1));
        vm.instance_field_set(id, "outHeight", JValue::Int(-1));
        return Ok(bitmap);
    }
    let requested = option(vm, options, "inSampleSize").max(1) as u32;
    let sample = 1i32 << (31 - requested.leading_zeros());
    if let Some(Native::Bitmap {
        width,
        height,
        pixels,
    }) = vm.arena.objects[bitmap.as_obj() as usize].native.as_mut()
    {
        if sample > 1 {
            let (w, h) = ((*width / sample).max(1), (*height / sample).max(1));
            let mut smaller = Vec::with_capacity((w * h) as usize);
            for y in 0..h {
                for x in 0..w {
                    let mut sum = [0u32; 4];
                    let mut count = 0;
                    for sy in y * sample..((y + 1) * sample).min(*height) {
                        for sx in x * sample..((x + 1) * sample).min(*width) {
                            let p = pixels[(sy * *width + sx) as usize];
                            for (i, shift) in [24, 16, 8, 0].iter().enumerate() {
                                sum[i] += (p >> shift) & 255;
                            }
                            count += 1;
                        }
                    }
                    let c = |i: usize| (sum[i] + count / 2) / count.max(1);
                    smaller.push((c(0) << 24) | (c(1) << 16) | (c(2) << 8) | c(3));
                }
            }
            (*width, *height, *pixels) = (w, h, smaller);
        }
        let (w, h) = (*width, *height);
        vm.instance_field_set(id, "outWidth", JValue::Int(w));
        vm.instance_field_set(id, "outHeight", JValue::Int(h));
    }
    Ok(bitmap)
}
fn decode_array(vm: &mut Vm, args: &[JValue]) -> R {
    let options = args.get(3).copied().unwrap_or(JValue::Null);
    let offset = args[1].as_int();
    let length = args[2].as_int();
    let JValue::Obj(array) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let Some(Native::Array(ArrayData::Byte(bytes))) = &vm.arena.objects[array as usize].native
    else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    if offset < 0
        || length < 0
        || (offset as usize)
            .checked_add(length as usize)
            .is_none_or(|n| n > bytes.len())
    {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/ArrayIndexOutOfBoundsException;",
            "Invalid image byte range",
        )));
    }
    if length as usize > BYTE_LIMIT {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    let bytes: Vec<u8> = bytes[offset as usize..offset as usize + length as usize]
        .iter()
        .map(|b| *b as u8)
        .collect();
    decode_with(vm, &bytes, options)
}

#[derive(Default)]
struct Encoded(Vec<u8>, bool);
impl Write for Encoded {
    fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        if self.0.len().saturating_add(bytes.len()) > BYTE_LIMIT {
            self.1 = true;
            return Err(std::io::Error::other("Encoded image exceeds byte limit"));
        }
        self.0.extend_from_slice(bytes);
        Ok(bytes.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}
fn compress(vm: &mut Vm, args: &[JValue]) -> R {
    let (w, h) = usable(vm, args[0])?;
    let quality = args[2].as_int();
    if !(0..=100).contains(&quality) {
        return Err(NatErr::Throw(vm.err_iae("Quality must be in 0..100")));
    }
    if args[1].is_null_ref() || args[3].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let format = match vm.payload_of(args[1]) {
        Some(Native::Enum { ordinal, .. }) => ordinal,
        _ => -1,
    };
    // JPEG, PNG, then WEBP, WEBP_LOSSY and WEBP_LOSSLESS. WebP is written
    // losslessly, the only WebP encoding available here; it is still WebP.
    if !(0..=4).contains(&format) {
        return Ok(JValue::Int(0));
    }
    charge(vm, w as usize * h as usize)?;
    let Some(Native::Bitmap { pixels, .. }) = &vm.arena.objects[args[0].as_obj() as usize].native
    else {
        unreachable!()
    };
    let mut raw = Vec::with_capacity(pixels.len() * if format == 0 { 3 } else { 4 });
    for p in pixels {
        raw.extend_from_slice(&[(p >> 16) as u8, (p >> 8) as u8, *p as u8]);
        if format != 0 {
            raw.push((p >> 24) as u8);
        }
    }
    let mut output = Encoded::default();
    let result = if format == 0 {
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut output, quality as u8).encode(
            &raw,
            w as u32,
            h as u32,
            ExtendedColorType::Rgb8,
        )
    } else if format == 1 {
        image::codecs::png::PngEncoder::new(&mut output).write_image(
            &raw,
            w as u32,
            h as u32,
            ExtendedColorType::Rgba8,
        )
    } else {
        image::codecs::webp::WebPEncoder::new_lossless(&mut output).write_image(
            &raw,
            w as u32,
            h as u32,
            ExtendedColorType::Rgba8,
        )
    };
    if output.1 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    if result.is_err() {
        return Ok(JValue::Int(0));
    }
    write_stream(vm, args[3], &output.0)?;
    Ok(JValue::Int(1))
}

fn rect(vm: &mut Vm, value: JValue) -> Result<(i64, i64, i64, i64), NatErr> {
    match vm.payload_of(value) {
        Some(Native::Rect {
            left,
            top,
            right,
            bottom,
        }) => Ok((
            i64::from(left),
            i64::from(top),
            i64::from(right),
            i64::from(bottom),
        )),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
/// `android.graphics.Point(x, y)` / `set(x, y)`: plain public int fields.
fn point_set(vm: &mut Vm, args: &[JValue]) -> R {
    let id = args[0].as_obj();
    vm.instance_field_set(id, "x", args[1]);
    vm.instance_field_set(id, "y", args[2]);
    Ok(JValue::Null)
}
fn rect_initialize(vm: &mut Vm, args: &[JValue]) -> R {
    let (left, top, right, bottom) = match args.len() {
        1 => (0, 0, 0, 0),
        2 => {
            let (l, t, r, b) = rect(vm, args[1])?;
            (l as i32, t as i32, r as i32, b as i32)
        }
        _ => (
            args[1].as_int(),
            args[2].as_int(),
            args[3].as_int(),
            args[4].as_int(),
        ),
    };
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::Rect {
        left,
        top,
        right,
        bottom,
    });
    Ok(JValue::Null)
}
fn rect_width(vm: &mut Vm, args: &[JValue]) -> R {
    let (l, _, r, _) = rect(vm, args[0])?;
    Ok(JValue::Int((r as i32).wrapping_sub(l as i32)))
}
fn rect_height(vm: &mut Vm, args: &[JValue]) -> R {
    let (_, t, _, b) = rect(vm, args[0])?;
    Ok(JValue::Int((b as i32).wrapping_sub(t as i32)))
}
fn draw(vm: &mut Vm, args: &[JValue]) -> R {
    let (sw, sh) = usable(vm, args[1])?;
    let (target, transform) = match vm.payload_of(args[0]) {
        Some(Native::Canvas {
            bitmap, transform, ..
        }) => (JValue::Obj(bitmap), transform),
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    if transform != [1., 0., 0., 1., 0., 0.] || !args[4].is_null_ref() {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/UnsupportedOperationException;",
            "Bitmap rectangle copies require an untransformed canvas and default paint",
        )));
    }
    let (tw, th) = usable(vm, target)?;
    let (sl, st, sr, sb) = if args[2].is_null_ref() {
        (0, 0, i64::from(sw), i64::from(sh))
    } else {
        rect(vm, args[2])?
    };
    let (mut dl, mut dt, mut dr, mut db) = rect(vm, args[3])?;
    if sl >= sr || st >= sb || dl >= dr || dt >= db {
        return Ok(JValue::Null);
    }
    let (mut sl, mut st, mut sr, mut sb) = (sl, st, sr, sb);
    if sl < 0 || st < 0 || sr > i64::from(sw) || sb > i64::from(sh) {
        // Like Android (Skia's bitmap device): clip the source to the
        // bitmap and shrink the destination by the same proportion.
        let (cl, ct, cr, cb) = (
            sl.max(0),
            st.max(0),
            sr.min(i64::from(sw)),
            sb.min(i64::from(sh)),
        );
        if cl >= cr || ct >= cb {
            return Ok(JValue::Null);
        }
        let x = |v: i64| dl + ((v - sl) as i128 * (dr - dl) as i128 / (sr - sl) as i128) as i64;
        let y = |v: i64| dt + ((v - st) as i128 * (db - dt) as i128 / (sb - st) as i128) as i64;
        (dl, dt, dr, db) = (x(cl), y(ct), x(cr), y(cb));
        (sl, st, sr, sb) = (cl, ct, cr, cb);
        if dl >= dr || dt >= db {
            return Ok(JValue::Null);
        }
    }
    let (left, top, right, bottom) = (
        dl.max(0),
        dt.max(0),
        dr.min(i64::from(tw)),
        db.min(i64::from(th)),
    );
    if left >= right || top >= bottom {
        return Ok(JValue::Null);
    }
    charge(vm, ((right - left) * (bottom - top)) as usize)?;
    // Snapshot only the crop, including when source and destination are equal.
    charge(vm, ((sr - sl) * (sb - st)) as usize)?;
    let Some(Native::Bitmap { pixels, .. }) = &vm.arena.objects[args[1].as_obj() as usize].native
    else {
        unreachable!()
    };
    let mut crop = Vec::with_capacity(((sr - sl) * (sb - st)) as usize);
    for row in st..sb {
        let begin = (row * i64::from(sw) + sl) as usize;
        crop.extend_from_slice(&pixels[begin..begin + (sr - sl) as usize]);
    }
    let Some(Native::Bitmap { pixels, .. }) =
        &mut vm.arena.objects[target.as_obj() as usize].native
    else {
        unreachable!()
    };
    for y in top..bottom {
        for x in left..right {
            let sx = (x - dl) * (sr - sl) / (dr - dl);
            let sy = (y - dt) * (sb - st) / (db - dt);
            let color = crop[(sy * (sr - sl) + sx) as usize];
            let slot = &mut pixels[(y * i64::from(tw) + x) as usize];
            let a = color >> 24;
            if a == 255 {
                *slot = color;
            } else if a != 0 {
                let da = *slot >> 24;
                let out_a = a + (da * (255 - a) + 127) / 255;
                let mut result = out_a << 24;
                for shift in [0, 8, 16] {
                    let c = (((color >> shift) & 255) * a
                        + (((*slot >> shift) & 255) * da * (255 - a) + 127) / 255
                        + out_a / 2)
                        / out_a;
                    result |= c << shift;
                }
                *slot = result;
            }
        }
    }
    Ok(JValue::Null)
}

/// Decoded and created bitmaps are ARGB_8888, Android's default.
fn bitmap_config(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let class = "Landroid/graphics/Bitmap$Config;";
    let field = dexvm::vm::FieldRef {
        class_desc: vm.intern(class),
        name: vm.intern("ARGB_8888"),
        ty: vm.intern(class),
    };
    vm.static_field_get(field).map_err(NatErr::Fatal)
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let enum_class = vm.ensure_class_by_desc("Ljava/lang/Enum;")?;
    // The Far Side and Broccoli Soup align their captions with
    // Layout.Alignment, which the interpreter has no class for.
    let alignment = super::kotlin_type_compat::marker(vm, ALIGNMENT);
    let class = &mut vm.classes[alignment as usize];
    class.is_interface = false;
    class.is_abstract = false;
    class.access_flags &= !(0x0200 | 0x0400);
    class.access_flags |= 0x0010 | 0x4000;
    class.clinit_state = 2;
    for (class, names) in [
        (
            "Landroid/graphics/Bitmap$Config;",
            &[
                "ALPHA_8",
                "RGB_565",
                "ARGB_4444",
                "ARGB_8888",
                "RGBA_F16",
                "HARDWARE",
                "RGBA_1010102",
            ][..],
        ),
        (
            "Landroid/graphics/Bitmap$CompressFormat;",
            &["JPEG", "PNG", "WEBP", "WEBP_LOSSY", "WEBP_LOSSLESS"][..],
        ),
        (
            ALIGNMENT,
            &[
                "ALIGN_NORMAL",
                "ALIGN_OPPOSITE",
                "ALIGN_CENTER",
                "ALIGN_LEFT",
                "ALIGN_RIGHT",
            ][..],
        ),
    ] {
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
    for name in ["<init>", "set"] {
        vm.register_native(NativeEntry {
            class: "Landroid/graphics/Point;",
            name,
            sig: "(II)V",
            instance: true,
            f: point_set,
        })?;
    }
    let point = vm.ensure_class_by_desc("Landroid/graphics/Point;")?;
    vm.classes[point as usize].superclass = Some(vm.ensure_class_by_desc("Ljava/lang/Object;")?);
    for field in ["x", "y"] {
        let (name, ty) = (vm.intern(field), vm.intern("I"));
        let class = &mut vm.classes[point as usize];
        if !class.field_offsets.contains_key(&(name, ty)) {
            let offset = class.instance_fields.len() as u32;
            class.instance_fields.push((name, ty, 1));
            class.field_offsets.insert((name, ty), offset);
        }
    }
    for (name, sig, f) in [
        (
            "<init>",
            "()V",
            rect_initialize as fn(&mut Vm, &[JValue]) -> R,
        ),
        ("<init>", "(IIII)V", rect_initialize),
        ("<init>", "(Landroid/graphics/Rect;)V", rect_initialize),
        ("set", "(IIII)V", rect_initialize),
        ("set", "(Landroid/graphics/Rect;)V", rect_initialize),
        ("width", "()I", rect_width),
        ("height", "()I", rect_height),
    ] {
        vm.register_native(NativeEntry {
            class: "Landroid/graphics/Rect;",
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    for (name, sig, instance, f) in [
        (
            "createBitmap",
            "(IILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;",
            false,
            create as fn(&mut Vm, &[JValue]) -> R,
        ),
        (
            "createBitmap",
            "(Landroid/graphics/Bitmap;IIII)Landroid/graphics/Bitmap;",
            false,
            crop,
        ),
        ("getWidth", "()I", true, width),
        ("getHeight", "()I", true, height),
        (
            "getConfig",
            "()Landroid/graphics/Bitmap$Config;",
            true,
            bitmap_config,
        ),
        ("getPixel", "(II)I", true, get_pixel),
        ("getPixels", "([IIIIIII)V", true, get_pixels),
        ("setPixels", "([IIIIIII)V", true, set_pixels),
        ("eraseColor", "(I)V", true, erase),
        (
            "copy",
            "(Landroid/graphics/Bitmap$Config;Z)Landroid/graphics/Bitmap;",
            true,
            copy,
        ),
        ("recycle", "()V", true, recycle),
        ("isRecycled", "()Z", true, recycled),
        (
            "compress",
            "(Landroid/graphics/Bitmap$CompressFormat;ILjava/io/OutputStream;)Z",
            true,
            compress,
        ),
    ] {
        vm.register_native(NativeEntry {
            class: BITMAP,
            name,
            sig,
            instance,
            f,
        })?;
    }
    for (name, sig, f) in [
        (
            "decodeStream",
            "(Ljava/io/InputStream;)Landroid/graphics/Bitmap;",
            decode_stream as fn(&mut Vm, &[JValue]) -> R,
        ),
        (
            "decodeByteArray",
            "([BII)Landroid/graphics/Bitmap;",
            decode_array,
        ),
        (
            "decodeByteArray",
            "([BIILandroid/graphics/BitmapFactory$Options;)Landroid/graphics/Bitmap;",
            decode_array,
        ),
        (
            "decodeStream",
            "(Ljava/io/InputStream;Landroid/graphics/Rect;Landroid/graphics/BitmapFactory$Options;)Landroid/graphics/Bitmap;",
            decode_stream,
        ),
    ] {
        vm.register_native(NativeEntry {
            class: "Landroid/graphics/BitmapFactory;",
            name,
            sig,
            instance: false,
            f,
        })?;
    }
    vm.register_native(NativeEntry {
        class: OPTIONS,
        name: "<init>",
        sig: "()V",
        instance: true,
        f: options_init,
    })?;
    let options = vm.ensure_class_by_desc(OPTIONS)?;
    for (field, ty) in OPTION_FIELDS {
        let (name, ty) = (vm.intern(field), vm.intern(ty));
        let class = &mut vm.classes[options as usize];
        if !class.field_offsets.contains_key(&(name, ty)) {
            let offset = class.instance_fields.len() as u32;
            class.instance_fields.push((name, ty, 1));
            class.field_offsets.insert((name, ty), offset);
        }
    }
    vm.register_native(NativeEntry{class:"Landroid/graphics/Canvas;",name:"drawBitmap",sig:"(Landroid/graphics/Bitmap;Landroid/graphics/Rect;Landroid/graphics/Rect;Landroid/graphics/Paint;)V",instance:true,f:draw})?;
    install_typefaces(vm)?;
    for class in ["Landroid/graphics/Paint;", "Landroid/text/TextPaint;"] {
        for (sig, f) in [
            ("()V", paint_new as dexvm::vm::NativeFn),
            ("(I)V", paint_new),
            ("(Landroid/graphics/Paint;)V", paint_copy),
        ] {
            vm.register_native(NativeEntry {
                class,
                name: "<init>",
                sig,
                instance: true,
                f,
            })?;
        }
    }
    Ok(())
}

const TYPEFACE: &str = "Landroid/graphics/Typeface;";
const ALIGNMENT: &str = "Landroid/text/Layout$Alignment;";

fn new_typeface(vm: &mut Vm) -> JValue {
    vm.alloc_native(TYPEFACE, Native::Opaque)
        .unwrap_or(JValue::Null)
}

fn typeface_create(vm: &mut Vm, _args: &[JValue]) -> R {
    vm.alloc_native(TYPEFACE, Native::Opaque)
        .map_err(NatErr::Fatal)
}

/// `Typeface.DEFAULT_BOLD`, `SERIF` and the other system faces, and the
/// `create`/`defaultFromStyle` factories. Text is not drawn yet, so a face
/// only has to exist: Broccoli Soup and The Far Side picked one before
/// laying out their captions and stopped when the field was missing.
fn install_typefaces(vm: &mut Vm) -> Result<(), JvmError> {
    let id = vm.ensure_class_by_desc(TYPEFACE)?;
    let ty = vm.intern(TYPEFACE);
    for name in [
        "DEFAULT",
        "DEFAULT_BOLD",
        "SANS_SERIF",
        "SERIF",
        "MONOSPACE",
    ] {
        let key = (vm.intern(name), ty);
        let class = &mut vm.classes[id as usize];
        if class.static_fields.contains_key(&key) {
            continue;
        }
        let slot = class.statics.len() as u32;
        class.statics.push(JValue::Null);
        class.statics_lazy.push(Some(new_typeface));
        class.static_fields.insert(key, (id, slot));
    }
    for (name, sig) in [
        (
            "create",
            "(Landroid/graphics/Typeface;I)Landroid/graphics/Typeface;",
        ),
        ("create", "(Ljava/lang/String;I)Landroid/graphics/Typeface;"),
        (
            "create",
            "(Landroid/graphics/Typeface;IZ)Landroid/graphics/Typeface;",
        ),
        ("defaultFromStyle", "(I)Landroid/graphics/Typeface;"),
    ] {
        vm.register_native(NativeEntry {
            class: TYPEFACE,
            name,
            sig,
            instance: false,
            f: typeface_create,
        })?;
    }
    // The interpreter's setTypeface read a third argument and panicked.
    for class in ["Landroid/graphics/Paint;", "Landroid/text/TextPaint;"] {
        vm.register_native(NativeEntry {
            class,
            name: "setTypeface",
            sig: "(Landroid/graphics/Typeface;)Landroid/graphics/Typeface;",
            instance: true,
            f: paint_set_typeface,
        })?;
    }
    Ok(())
}

/// `Paint.setTypeface(face)` returns the face it was given.
fn paint_set_typeface(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    Ok(args[1])
}

/// `Paint()` and `TextPaint()`: the interpreter's constructor expected a
/// paint payload that nothing created, so every `Paint()` threw
/// NullPointerException (Broccoli Soup, and the descramblers that pass a
/// Paint to drawBitmap). Android's defaults: opaque black, 12px text, fill.
pub(super) fn paint_new(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::Paint {
        color: 0xff00_0000_u32 as i32,
        text_size: 12.0,
        stroke_width: 0.0,
        style: 0,
    });
    Ok(JValue::Null)
}
/// `Paint(Paint)`: the same settings, and the same color filter, which
/// image_filter_compat keeps in the fields, and its own copy of the text
/// settings canvas_text_compat keeps after them.
pub(super) fn paint_copy(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() || args[1].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let source = &vm.arena.objects[args[1].as_obj() as usize];
    let native = match &source.native {
        Some(Native::Paint { .. }) => source.native.clone(),
        _ => None,
    };
    let fields = source.fields.clone();
    if native.is_none() {
        paint_new(vm, &args[..1])?;
    } else {
        vm.arena.objects[args[0].as_obj() as usize].native = native;
    }
    vm.arena.objects[args[0].as_obj() as usize].fields = fields;
    super::canvas_text_compat::detach_text_state(vm, args[0]).map_err(NatErr::Fatal)?;
    Ok(JValue::Null)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn static_get(vm: &mut Vm, class: &str, name: &str, ty: &str) -> JValue {
        let field = dexvm::vm::FieldRef {
            name: vm.intern(name),
            ty: vm.intern(ty),
            class_desc: vm.intern(class),
        };
        vm.static_field_get(field).unwrap()
    }

    #[test]
    fn system_typefaces_and_alignments_exist_for_caption_layouts() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        for name in [
            "DEFAULT",
            "DEFAULT_BOLD",
            "SANS_SERIF",
            "SERIF",
            "MONOSPACE",
        ] {
            let face = static_get(&mut vm, TYPEFACE, name, TYPEFACE);
            let class = vm.object_class(face).unwrap();
            assert_eq!(
                vm.class_desc_str(class),
                "android.graphics.Typeface",
                "{name}"
            );
            // The same face every time, like Android's constants.
            assert_eq!(static_get(&mut vm, TYPEFACE, name, TYPEFACE), face);
        }
        let paint = vm
            .alloc_native("Landroid/text/TextPaint;", Native::Opaque)
            .unwrap();
        let bold = static_get(&mut vm, TYPEFACE, "DEFAULT_BOLD", TYPEFACE);
        assert_eq!(paint_set_typeface(&mut vm, &[paint, bold]).unwrap(), bold);
        let created = typeface_create(&mut vm, &[bold, JValue::Int(1)]).unwrap();
        assert!(!created.is_null_ref());
        for (ordinal, name) in ["ALIGN_NORMAL", "ALIGN_OPPOSITE", "ALIGN_CENTER"]
            .iter()
            .enumerate()
        {
            let value = static_get(&mut vm, ALIGNMENT, name, ALIGNMENT);
            assert!(matches!(
                vm.payload_of(value),
                Some(Native::Enum { name: found, ordinal: o }) if found == *name && o == ordinal as i32
            ));
        }
        let alignment = vm.ensure_class_by_desc(ALIGNMENT).unwrap();
        assert!(!vm.classes[alignment as usize].is_interface);
    }

    #[test]
    fn paints_start_with_androids_defaults_and_copy_their_settings() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let paint = vm
            .alloc_native("Landroid/text/TextPaint;", Native::Opaque)
            .unwrap();
        vm.arena.objects[paint.as_obj() as usize].native = None;
        paint_new(&mut vm, &[paint]).unwrap();
        assert!(matches!(
            vm.payload_of(paint),
            Some(Native::Paint { color, text_size, .. }) if color == 0xff00_0000_u32 as i32 && text_size == 12.0
        ));
        if let Some(Native::Paint { color, .. }) =
            vm.arena.objects[paint.as_obj() as usize].native.as_mut()
        {
            *color = 0x0012_3456;
        }
        vm.arena.objects[paint.as_obj() as usize].fields = vec![JValue::Float(1.0)];
        let copy = vm
            .alloc_native("Landroid/graphics/Paint;", Native::Opaque)
            .unwrap();
        paint_copy(&mut vm, &[copy, paint]).unwrap();
        assert!(matches!(
            vm.payload_of(copy),
            Some(Native::Paint {
                color: 0x0012_3456,
                ..
            })
        ));
        assert_eq!(vm.arena.objects[copy.as_obj() as usize].fields.len(), 1);
    }
    #[test]
    fn rectangle_copies_clip_and_pixel_arrays_support_negative_stride() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let source = allocate(
            &mut vm,
            2,
            2,
            vec![0xffff0000, 0xff00ff00, 0xff0000ff, 0xffffffff],
        )
        .unwrap();
        let target = allocate(&mut vm, 2, 2, vec![0; 4]).unwrap();
        let canvas = vm
            .alloc_native(
                "Landroid/graphics/Canvas;",
                Native::Canvas {
                    bitmap: target.as_obj(),
                    transform: [1., 0., 0., 1., 0., 0.],
                    stack: vec![],
                },
            )
            .unwrap();
        let dst = vm
            .alloc_native(
                "Landroid/graphics/Rect;",
                Native::Rect {
                    left: -1,
                    top: 0,
                    right: 1,
                    bottom: 2,
                },
            )
            .unwrap();
        draw(&mut vm, &[canvas, source, JValue::Null, dst, JValue::Null]).unwrap();
        assert_eq!(
            get_pixel(&mut vm, &[target, JValue::Int(0), JValue::Int(0)])
                .unwrap()
                .as_int() as u32,
            0xff00ff00
        );
        assert_eq!(
            get_pixel(&mut vm, &[target, JValue::Int(0), JValue::Int(1)])
                .unwrap()
                .as_int() as u32,
            0xffffffff
        );
        let invalid = vm
            .alloc_native(
                "Landroid/graphics/Rect;",
                Native::Rect {
                    left: i32::MIN,
                    top: 0,
                    right: i32::MAX,
                    bottom: 2,
                },
            )
            .unwrap();
        // Android clips a source that runs outside the bitmap; this one maps to
        // an empty destination, so nothing is drawn.
        draw(&mut vm, &[canvas, source, invalid, dst, JValue::Null]).unwrap();
        assert_eq!(
            get_pixel(&mut vm, &[target, JValue::Int(0), JValue::Int(0)])
                .unwrap()
                .as_int() as u32,
            0xff00ff00
        );
        let blank = allocate(&mut vm, 2, 2, vec![0; 4]).unwrap();
        let onto_blank = vm
            .alloc_native(
                "Landroid/graphics/Canvas;",
                Native::Canvas {
                    bitmap: blank.as_obj(),
                    transform: [1., 0., 0., 1., 0., 0.],
                    stack: vec![],
                },
            )
            .unwrap();
        let half_outside = vm
            .alloc_native(
                "Landroid/graphics/Rect;",
                Native::Rect {
                    left: 1,
                    top: 0,
                    right: 3,
                    bottom: 2,
                },
            )
            .unwrap();
        let whole = vm
            .alloc_native(
                "Landroid/graphics/Rect;",
                Native::Rect {
                    left: 0,
                    top: 0,
                    right: 2,
                    bottom: 2,
                },
            )
            .unwrap();
        draw(
            &mut vm,
            &[onto_blank, source, half_outside, whole, JValue::Null],
        )
        .unwrap();
        let pixels: Vec<u32> = [(0, 0), (1, 0), (0, 1), (1, 1)]
            .iter()
            .map(|&(x, y)| {
                get_pixel(&mut vm, &[blank, JValue::Int(x), JValue::Int(y)])
                    .unwrap()
                    .as_int() as u32
            })
            .collect();
        // The source's right column fills the left half; the rest is untouched.
        assert_eq!(pixels, vec![0xff00ff00, 0, 0xffffffff, 0]);
        let array = vm
            .alloc_native("[I", Native::Array(ArrayData::Int(vec![0; 4])))
            .unwrap();
        let args = [
            source,
            array,
            JValue::Int(2),
            JValue::Int(-2),
            JValue::Int(0),
            JValue::Int(0),
            JValue::Int(2),
            JValue::Int(2),
        ];
        get_pixels(&mut vm, &args).unwrap();
        assert!(
            matches!(vm.payload_of(array),Some(Native::Array(ArrayData::Int(p))) if p==vec![0xff0000ffu32 as i32,-1,0xffff0000u32 as i32,0xff00ff00u32 as i32])
        );
        let mut set = args;
        set[0] = target;
        set_pixels(&mut vm, &set).unwrap();
        assert_eq!(
            get_pixel(&mut vm, &[target, JValue::Int(1), JValue::Int(1)])
                .unwrap()
                .as_int(),
            -1
        );
        let mut bad = args;
        bad[2] = JValue::Int(-1);
        assert!(get_pixels(&mut vm, &bad).is_err());
        recycle(&mut vm, &[source]).unwrap();
        assert!(draw(&mut vm, &[canvas, source, JValue::Null, dst, JValue::Null]).is_err());
    }
    #[test]
    fn codecs_ranges_recycling_and_overflow_are_real_and_bounded() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let mut encoded = Vec::new();
        image::codecs::png::PngEncoder::new(&mut encoded)
            .write_image(
                &[250, 30, 60, 255, 10, 220, 40, 255],
                2,
                1,
                ExtendedColorType::Rgba8,
            )
            .unwrap();
        let mut padded = vec![1, 2, 3];
        padded.extend_from_slice(&encoded);
        padded.push(4);
        let array = vm
            .alloc_native(
                "[B",
                Native::Array(ArrayData::Byte(
                    padded.into_iter().map(|b| b as i8).collect(),
                )),
            )
            .unwrap();
        let bitmap = vm
            .invoke_static(
                "Landroid/graphics/BitmapFactory;",
                "decodeByteArray",
                "([BII)Landroid/graphics/Bitmap;",
                vec![array, JValue::Int(3), JValue::Int(encoded.len() as i32)],
            )
            .unwrap();
        assert_eq!(
            get_pixel(&mut vm, &[bitmap, JValue::Int(0), JValue::Int(0)])
                .unwrap()
                .as_int() as u32,
            0xfffa1e3c
        );
        assert!(decode_array(&mut vm, &[array, JValue::Int(-1), JValue::Int(1)]).is_err());
        for format in [0, 1] {
            let fmt = vm
                .alloc_native(
                    "Landroid/graphics/Bitmap$CompressFormat;",
                    Native::Enum {
                        name: if format == 0 { "JPEG" } else { "PNG" }.into(),
                        ordinal: format,
                    },
                )
                .unwrap();
            let stream = vm
                .alloc_native(
                    "Ljava/io/ByteArrayOutputStream;",
                    Native::ByteArrayOutputStream(vec![]),
                )
                .unwrap();
            assert_eq!(
                compress(&mut vm, &[bitmap, fmt, JValue::Int(90), stream]).unwrap(),
                JValue::Int(1)
            );
            let Some(Native::ByteArrayOutputStream(bytes)) = vm.payload_of(stream) else {
                panic!()
            };
            assert_eq!(image::load_from_memory(&bytes).unwrap().width(), 2);
        }
        assert!(matches!(
            size(&mut vm, i32::MAX, i32::MAX),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
        assert!(crop(
            &mut vm,
            &[
                bitmap,
                JValue::Int(i32::MAX),
                JValue::Int(0),
                JValue::Int(2),
                JValue::Int(1)
            ]
        )
        .is_err());
        recycle(&mut vm, &[bitmap]).unwrap();
        assert_eq!(recycled(&mut vm, &[bitmap]).unwrap(), JValue::Int(1));
        assert!(get_pixel(&mut vm, &[bitmap, JValue::Int(0), JValue::Int(0)]).is_err());
        assert!(decode(&mut vm, b"broken image").unwrap().is_null_ref());
    }
    #[test]
    fn points_store_public_coordinates() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let class = vm.ensure_class_by_desc("Landroid/graphics/Point;").unwrap();
        let point = vm.alloc_instance(class).unwrap();
        point_set(
            &mut vm,
            &[JValue::Obj(point), JValue::Int(390), JValue::Int(844)],
        )
        .unwrap();
        assert_eq!(vm.instance_field(point, "x"), Some(JValue::Int(390)));
        assert_eq!(vm.instance_field(point, "y"), Some(JValue::Int(844)));
    }
}
