//! android.graphics.Matrix, ColorMatrix and ColorMatrixColorFilter, and
//! Canvas.drawBitmap(bitmap, matrix, paint): page descramblers that mirror
//! or recolor images while redrawing them.
//!
//! Matrix fields hold the affine transform [a, b, c, d, tx, ty]
//! (x' = a·x + c·y + tx, y' = b·x + d·y + ty), the Canvas convention.
//! Color matrices hold Android's 4×5 row-major values; a Paint keeps its
//! filter's 20 values in its own field list.
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, Native},
    NatErr, NativeEntry, NativeFn, Vm,
};
use dexvm::JValue;
type R = Result<JValue, NatErr>;

const MATRIX: &str = "Landroid/graphics/Matrix;";
const COLOR_MATRIX: &str = "Landroid/graphics/ColorMatrix;";
const COLOR_FILTER: &str = "Landroid/graphics/ColorMatrixColorFilter;";
const IDENTITY: [f32; 6] = [1.0, 0.0, 0.0, 1.0, 0.0, 0.0];
const COLOR_IDENTITY: [f32; 20] = [
    1.0, 0.0, 0.0, 0.0, 0.0, //
    0.0, 1.0, 0.0, 0.0, 0.0, //
    0.0, 0.0, 1.0, 0.0, 0.0, //
    0.0, 0.0, 0.0, 1.0, 0.0,
];
const MAX_PIXELS: i64 = 64 * 1024 * 1024;

fn charge(vm: &mut Vm, cost: i64) -> Result<(), NatErr> {
    if vm.budget <= cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}

fn register(
    vm: &mut Vm,
    class: &'static str,
    name: &'static str,
    sig: &'static str,
    instance: bool,
    f: NativeFn,
) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class,
        name,
        sig,
        instance,
        f,
    })
}

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}

fn float(value: JValue) -> f32 {
    match value {
        JValue::Float(v) => v,
        JValue::Int(v) => f32::from_bits(v as u32),
        _ => 0.0,
    }
}

fn floats<const N: usize>(vm: &Vm, object: JValue) -> Option<[f32; N]> {
    if object.is_null_ref() {
        return None;
    }
    let fields = &vm.arena.objects.get(object.as_obj() as usize)?.fields;
    if fields.len() < N {
        return None;
    }
    let mut out = [0.0; N];
    for (slot, value) in out.iter_mut().zip(fields.iter()) {
        *slot = float(*value);
    }
    Some(out)
}

fn store(vm: &mut Vm, object: JValue, values: &[f32]) -> Result<(), NatErr> {
    if object.is_null_ref() {
        return Err(npe(vm));
    }
    vm.arena.objects[object.as_obj() as usize].fields =
        values.iter().map(|v| JValue::Float(*v)).collect();
    Ok(())
}

fn float_array(vm: &mut Vm, value: JValue, len: usize) -> Result<Vec<f32>, NatErr> {
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Float(values))) if values.len() >= len => {
            Ok(values[..len].to_vec())
        }
        Some(Native::Array(_)) => Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/ArrayIndexOutOfBoundsException;",
            "array too short",
        ))),
        _ => Err(npe(vm)),
    }
}

/// `after ∘ before`: apply `before` first.
fn compose(after: [f32; 6], before: [f32; 6]) -> [f32; 6] {
    let [a1, b1, c1, d1, x1, y1] = after;
    let [a2, b2, c2, d2, x2, y2] = before;
    [
        a1 * a2 + c1 * b2,
        b1 * a2 + d1 * b2,
        a1 * c2 + c1 * d2,
        b1 * c2 + d1 * d2,
        a1 * x2 + c1 * y2 + x1,
        b1 * x2 + d1 * y2 + y1,
    ]
}

fn invert(m: [f32; 6]) -> Option<[f32; 6]> {
    let [a, b, c, d, x, y] = m;
    let det = a * d - b * c;
    if det.abs() < 1e-12 || !det.is_finite() {
        return None;
    }
    let (ia, ib, ic, id) = (d / det, -b / det, -c / det, a / det);
    Some([ia, ib, ic, id, -(ia * x + ic * y), -(ib * x + id * y)])
}

fn scale(sx: f32, sy: f32, px: f32, py: f32) -> [f32; 6] {
    [sx, 0.0, 0.0, sy, px - sx * px, py - sy * py]
}

fn rotate(degrees: f32, px: f32, py: f32) -> [f32; 6] {
    let (sin, cos) = degrees.to_radians().sin_cos();
    let turn = [cos, sin, -sin, cos, 0.0, 0.0];
    compose(
        [1.0, 0.0, 0.0, 1.0, px, py],
        compose(turn, [1.0, 0.0, 0.0, 1.0, -px, -py]),
    )
}

fn matrix_of(vm: &mut Vm, value: JValue) -> Result<[f32; 6], NatErr> {
    if value.is_null_ref() {
        return Ok(IDENTITY);
    }
    Ok(floats::<6>(vm, value).unwrap_or(IDENTITY))
}

fn update(vm: &mut Vm, args: &[JValue], change: impl FnOnce([f32; 6]) -> [f32; 6]) -> R {
    let current = matrix_of(vm, args[0])?;
    store(vm, args[0], &change(current))?;
    Ok(JValue::Int(1))
}

fn matrix_init(vm: &mut Vm, args: &[JValue]) -> R {
    store(vm, args[0], &IDENTITY)?;
    Ok(JValue::Null)
}

fn matrix_copy(vm: &mut Vm, args: &[JValue]) -> R {
    let source = matrix_of(vm, args[1])?;
    store(vm, args[0], &source)?;
    Ok(JValue::Null)
}

fn matrix_reset(vm: &mut Vm, args: &[JValue]) -> R {
    store(vm, args[0], &IDENTITY)?;
    Ok(JValue::Null)
}

fn post_scale(vm: &mut Vm, args: &[JValue]) -> R {
    let s = scale(float(args[1]), float(args[2]), 0.0, 0.0);
    update(vm, args, |m| compose(s, m))
}

fn post_scale_pivot(vm: &mut Vm, args: &[JValue]) -> R {
    let s = scale(
        float(args[1]),
        float(args[2]),
        float(args[3]),
        float(args[4]),
    );
    update(vm, args, |m| compose(s, m))
}

fn pre_scale(vm: &mut Vm, args: &[JValue]) -> R {
    let s = scale(float(args[1]), float(args[2]), 0.0, 0.0);
    update(vm, args, |m| compose(m, s))
}

fn pre_scale_pivot(vm: &mut Vm, args: &[JValue]) -> R {
    let s = scale(
        float(args[1]),
        float(args[2]),
        float(args[3]),
        float(args[4]),
    );
    update(vm, args, |m| compose(m, s))
}

fn set_scale(vm: &mut Vm, args: &[JValue]) -> R {
    store(
        vm,
        args[0],
        &scale(float(args[1]), float(args[2]), 0.0, 0.0),
    )?;
    Ok(JValue::Null)
}

fn set_scale_pivot(vm: &mut Vm, args: &[JValue]) -> R {
    store(
        vm,
        args[0],
        &scale(
            float(args[1]),
            float(args[2]),
            float(args[3]),
            float(args[4]),
        ),
    )?;
    Ok(JValue::Null)
}

fn post_translate(vm: &mut Vm, args: &[JValue]) -> R {
    let t = [1.0, 0.0, 0.0, 1.0, float(args[1]), float(args[2])];
    update(vm, args, |m| compose(t, m))
}

fn pre_translate(vm: &mut Vm, args: &[JValue]) -> R {
    let t = [1.0, 0.0, 0.0, 1.0, float(args[1]), float(args[2])];
    update(vm, args, |m| compose(m, t))
}

fn set_translate(vm: &mut Vm, args: &[JValue]) -> R {
    store(
        vm,
        args[0],
        &[1.0, 0.0, 0.0, 1.0, float(args[1]), float(args[2])],
    )?;
    Ok(JValue::Null)
}

fn post_rotate(vm: &mut Vm, args: &[JValue]) -> R {
    let r = rotate(float(args[1]), 0.0, 0.0);
    update(vm, args, |m| compose(r, m))
}

fn post_rotate_pivot(vm: &mut Vm, args: &[JValue]) -> R {
    let r = rotate(float(args[1]), float(args[2]), float(args[3]));
    update(vm, args, |m| compose(r, m))
}

fn pre_rotate(vm: &mut Vm, args: &[JValue]) -> R {
    let r = rotate(float(args[1]), 0.0, 0.0);
    update(vm, args, |m| compose(m, r))
}

fn set_rotate(vm: &mut Vm, args: &[JValue]) -> R {
    store(vm, args[0], &rotate(float(args[1]), 0.0, 0.0))?;
    Ok(JValue::Null)
}

fn is_identity(vm: &mut Vm, args: &[JValue]) -> R {
    let m = matrix_of(vm, args[0])?;
    Ok(JValue::Int(i32::from(m == IDENTITY)))
}

// ---- color matrices ----

fn color_init(vm: &mut Vm, args: &[JValue]) -> R {
    store(vm, args[0], &COLOR_IDENTITY)?;
    Ok(JValue::Null)
}

fn color_init_values(vm: &mut Vm, args: &[JValue]) -> R {
    let values = float_array(vm, args[1], 20)?;
    store(vm, args[0], &values)?;
    Ok(JValue::Null)
}

fn color_init_copy(vm: &mut Vm, args: &[JValue]) -> R {
    let values = floats::<20>(vm, args[1]).unwrap_or(COLOR_IDENTITY);
    store(vm, args[0], &values)?;
    Ok(JValue::Null)
}

fn color_saturation(vm: &mut Vm, args: &[JValue]) -> R {
    let s = float(args[1]);
    let inv = 1.0 - s;
    let (r, g, b) = (0.213 * inv, 0.715 * inv, 0.072 * inv);
    store(
        vm,
        args[0],
        &[
            r + s,
            g,
            b,
            0.0,
            0.0, //
            r,
            g + s,
            b,
            0.0,
            0.0, //
            r,
            g,
            b + s,
            0.0,
            0.0, //
            0.0,
            0.0,
            0.0,
            1.0,
            0.0,
        ],
    )?;
    Ok(JValue::Null)
}

fn color_reset(vm: &mut Vm, args: &[JValue]) -> R {
    store(vm, args[0], &COLOR_IDENTITY)?;
    Ok(JValue::Null)
}

fn color_get_array(vm: &mut Vm, args: &[JValue]) -> R {
    let values = floats::<20>(vm, args[0]).unwrap_or(COLOR_IDENTITY);
    vm.alloc_native("[F", Native::Array(ArrayData::Float(values.to_vec())))
        .map_err(NatErr::Fatal)
}

/// Paint.setColorFilter: the paint keeps the filter's values (or none).
fn set_color_filter(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    let values = if args[1].is_null_ref() {
        None
    } else {
        floats::<20>(vm, args[1])
    };
    let values = values
        .map(|v| v.iter().map(|f| JValue::Float(*f)).collect())
        .unwrap_or_default();
    let fields = super::canvas_text_compat::keep_text_state(vm, args[0], values);
    vm.arena.objects[args[0].as_obj() as usize].fields = fields;
    Ok(args[1])
}

fn apply_color(filter: &[f32; 20], pixel: u32) -> u32 {
    let channels = [
        (pixel >> 16) & 0xff,
        (pixel >> 8) & 0xff,
        pixel & 0xff,
        pixel >> 24,
    ]
    .map(|c| c as f32);
    let mut out = [0u32; 4];
    for (row, slot) in out.iter_mut().enumerate() {
        let m = &filter[row * 5..row * 5 + 5];
        let value = m[0] * channels[0]
            + m[1] * channels[1]
            + m[2] * channels[2]
            + m[3] * channels[3]
            + m[4];
        *slot = value.round().clamp(0.0, 255.0) as u32;
    }
    (out[3] << 24) | (out[0] << 16) | (out[1] << 8) | out[2]
}

fn blend(dst: u32, src: u32) -> u32 {
    let alpha = src >> 24;
    match alpha {
        255 => src,
        0 => dst,
        _ => {
            let inv = 255 - alpha;
            let mix = |shift: u32| {
                ((((src >> shift) & 0xff) * alpha + ((dst >> shift) & 0xff) * inv) / 255) << shift
            };
            let out_alpha = (alpha + ((dst >> 24) * inv) / 255).min(255) << 24;
            out_alpha | mix(16) | mix(8) | mix(0)
        }
    }
}

fn bitmap(vm: &Vm, value: JValue) -> Option<(i32, i32, Vec<u32>)> {
    match vm.payload_of(value) {
        Some(Native::Bitmap {
            width,
            height,
            pixels,
        }) => Some((width, height, pixels)),
        _ => None,
    }
}

/// `Canvas.drawBitmap(bitmap, matrix, paint)`: nearest-neighbour sampling
/// through the inverse of canvas transform ∘ matrix, then the paint filter.
fn draw_bitmap_matrix(vm: &mut Vm, args: &[JValue]) -> R {
    let (canvas_bitmap, canvas_transform) = match vm.payload_of(args[0]) {
        Some(Native::Canvas {
            bitmap, transform, ..
        }) => (bitmap, transform),
        _ => return Err(npe(vm)),
    };
    let (src_w, src_h, src) = bitmap(vm, args[1]).ok_or_else(|| npe(vm))?;
    let (dst_w, dst_h, _) = bitmap(vm, JValue::Obj(canvas_bitmap)).ok_or_else(|| npe(vm))?;
    let matrix = matrix_of(vm, args[2])?;
    let filter = if args[3].is_null_ref() {
        None
    } else {
        floats::<20>(vm, args[3])
    };
    let pixels = i64::from(dst_w.max(0)) * i64::from(dst_h.max(0));
    if pixels > MAX_PIXELS {
        return Err(NatErr::Throw(
            vm.throwable_of("Ljava/lang/OutOfMemoryError;", "bitmap too large"),
        ));
    }
    charge(vm, 1 + pixels / 1024)?;
    let Some(inverse) = invert(compose(canvas_transform, matrix)) else {
        return Ok(JValue::Null);
    };
    let Some(Native::Bitmap { pixels: dst, .. }) =
        vm.arena.objects[canvas_bitmap as usize].native.as_mut()
    else {
        return Ok(JValue::Null);
    };
    for y in 0..dst_h {
        for x in 0..dst_w {
            let (fx, fy) = (x as f32 + 0.5, y as f32 + 0.5);
            let sx = (inverse[0] * fx + inverse[2] * fy + inverse[4]).floor();
            let sy = (inverse[1] * fx + inverse[3] * fy + inverse[5]).floor();
            if sx < 0.0 || sy < 0.0 || sx >= src_w as f32 || sy >= src_h as f32 {
                continue;
            }
            let Some(&pixel) = src.get(sy as usize * src_w as usize + sx as usize) else {
                continue;
            };
            let pixel = filter.as_ref().map_or(pixel, |f| apply_color(f, pixel));
            let index = y as usize * dst_w as usize + x as usize;
            if let Some(slot) = dst.get_mut(index) {
                *slot = blend(*slot, pixel);
            }
        }
    }
    Ok(JValue::Null)
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    register(vm, MATRIX, "<init>", "()V", true, matrix_init)?;
    register(
        vm,
        MATRIX,
        "<init>",
        "(Landroid/graphics/Matrix;)V",
        true,
        matrix_copy,
    )?;
    register(
        vm,
        MATRIX,
        "set",
        "(Landroid/graphics/Matrix;)V",
        true,
        matrix_copy,
    )?;
    register(vm, MATRIX, "reset", "()V", true, matrix_reset)?;
    register(vm, MATRIX, "isIdentity", "()Z", true, is_identity)?;
    register(vm, MATRIX, "postScale", "(FF)Z", true, post_scale)?;
    register(vm, MATRIX, "postScale", "(FFFF)Z", true, post_scale_pivot)?;
    register(vm, MATRIX, "preScale", "(FF)Z", true, pre_scale)?;
    register(vm, MATRIX, "preScale", "(FFFF)Z", true, pre_scale_pivot)?;
    register(vm, MATRIX, "setScale", "(FF)V", true, set_scale)?;
    register(vm, MATRIX, "setScale", "(FFFF)V", true, set_scale_pivot)?;
    register(vm, MATRIX, "postTranslate", "(FF)Z", true, post_translate)?;
    register(vm, MATRIX, "preTranslate", "(FF)Z", true, pre_translate)?;
    register(vm, MATRIX, "setTranslate", "(FF)V", true, set_translate)?;
    register(vm, MATRIX, "postRotate", "(F)Z", true, post_rotate)?;
    register(vm, MATRIX, "postRotate", "(FFF)Z", true, post_rotate_pivot)?;
    register(vm, MATRIX, "preRotate", "(F)Z", true, pre_rotate)?;
    register(vm, MATRIX, "setRotate", "(F)V", true, set_rotate)?;

    register(vm, COLOR_MATRIX, "<init>", "()V", true, color_init)?;
    register(vm, COLOR_MATRIX, "<init>", "([F)V", true, color_init_values)?;
    register(
        vm,
        COLOR_MATRIX,
        "<init>",
        "(Landroid/graphics/ColorMatrix;)V",
        true,
        color_init_copy,
    )?;
    register(vm, COLOR_MATRIX, "set", "([F)V", true, color_init_values)?;
    register(
        vm,
        COLOR_MATRIX,
        "set",
        "(Landroid/graphics/ColorMatrix;)V",
        true,
        color_init_copy,
    )?;
    register(vm, COLOR_MATRIX, "reset", "()V", true, color_reset)?;
    register(
        vm,
        COLOR_MATRIX,
        "setSaturation",
        "(F)V",
        true,
        color_saturation,
    )?;
    register(vm, COLOR_MATRIX, "getArray", "()[F", true, color_get_array)?;
    register(
        vm,
        COLOR_FILTER,
        "<init>",
        "(Landroid/graphics/ColorMatrix;)V",
        true,
        color_init_copy,
    )?;
    register(vm, COLOR_FILTER, "<init>", "([F)V", true, color_init_values)?;
    let filter = vm.ensure_class_by_desc(COLOR_FILTER)?;
    register(
        vm,
        "Landroid/graphics/ColorFilter;",
        "<init>",
        "()V",
        true,
        |_, _| Ok(JValue::Null),
    )?;
    let base = vm.ensure_class_by_desc("Landroid/graphics/ColorFilter;")?;
    vm.classes[filter as usize].superclass = Some(base);
    register(
        vm,
        "Landroid/graphics/Paint;",
        "setColorFilter",
        "(Landroid/graphics/ColorFilter;)Landroid/graphics/ColorFilter;",
        true,
        set_color_filter,
    )?;
    register(
        vm,
        "Landroid/graphics/Canvas;",
        "drawBitmap",
        "(Landroid/graphics/Bitmap;Landroid/graphics/Matrix;Landroid/graphics/Paint;)V",
        true,
        draw_bitmap_matrix,
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mirrored_and_inverted_drawing() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let red = 0xffff_0000;
        let blue = 0xff00_00ff;
        let source = vm
            .alloc_native(
                "Landroid/graphics/Bitmap;",
                Native::Bitmap {
                    width: 2,
                    height: 1,
                    pixels: vec![red, blue],
                },
            )
            .unwrap();
        let target = vm
            .alloc_native(
                "Landroid/graphics/Bitmap;",
                Native::Bitmap {
                    width: 2,
                    height: 1,
                    pixels: vec![0, 0],
                },
            )
            .unwrap();
        let canvas = vm
            .alloc_native(
                "Landroid/graphics/Canvas;",
                Native::Canvas {
                    bitmap: target.as_obj(),
                    transform: IDENTITY,
                    stack: vec![],
                },
            )
            .unwrap();
        let class = vm.ensure_class_by_desc(MATRIX).unwrap();
        let matrix = JValue::Obj(vm.alloc_instance(class).unwrap());
        matrix_init(&mut vm, &[matrix]).unwrap();
        // Horizontal mirror around the image centre.
        post_scale_pivot(
            &mut vm,
            &[
                matrix,
                JValue::Float(-1.0),
                JValue::Float(1.0),
                JValue::Float(1.0),
                JValue::Float(0.5),
            ],
        )
        .unwrap();
        let paint = vm
            .alloc_native("Landroid/graphics/Paint;", Native::Opaque)
            .unwrap();
        let invert = [
            -1.0, 0.0, 0.0, 0.0, 255.0, //
            0.0, -1.0, 0.0, 0.0, 255.0, //
            0.0, 0.0, -1.0, 0.0, 255.0, //
            0.0, 0.0, 0.0, 1.0, 0.0f32,
        ];
        let values = vm
            .alloc_native("[F", Native::Array(ArrayData::Float(invert.to_vec())))
            .unwrap();
        let filter_class = vm.ensure_class_by_desc(COLOR_FILTER).unwrap();
        let filter = JValue::Obj(vm.alloc_instance(filter_class).unwrap());
        color_init_values(&mut vm, &[filter, values]).unwrap();
        set_color_filter(&mut vm, &[paint, filter]).unwrap();
        draw_bitmap_matrix(&mut vm, &[canvas, source, matrix, paint]).unwrap();
        let (_, _, pixels) = bitmap(&vm, target).unwrap();
        // Mirrored: blue first, red second; inverted: yellow, cyan.
        assert_eq!(pixels, vec![0xffff_ff00, 0xff00_ffff]);
    }
}
