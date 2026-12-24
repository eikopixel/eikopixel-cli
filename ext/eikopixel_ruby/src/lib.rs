//! Ruby bindings for `eikopixel`: the Eikogram Pixel Model — the format-free
//! raster surface and its projection vocabulary.
//!
//! A [`Surface`] is a decoded, format-free pixel surface. Format models
//! project to and from it through the crate's `ToSurface` / `FromSurface`
//! traits; the vocabulary here contains no concrete image format.
//!
//! The Ruby surface is the `Eikopixel` module:
//!
//! ```ruby
//! require "eikopixel"
//!
//! surface = Eikopixel::Surface.from_rgba8(2, 1, "\x07\x00\x00\xff\x07\x00\x00\xff".b)
//! surface.width        # => 2
//! surface.height       # => 1
//! surface.stride       # => 8
//! surface.pixels       # => the row-major pixel bytes (ASCII-8BIT)
//! surface.color_type   # => :rgba8
//! surface.color_space  # => :srgb
//! surface.palette      # => []
//! surface.rgba8_pixels # => the tightly packed RGBA-8 bytes
//! ```
//!
//! `ColorType` and `ColorSpace` name the enum variants as Symbols, exposed as
//! constants (`Eikopixel::ColorType::RGBA8`, `Eikopixel::ColorSpace::SRGB`, ...).
//! A surface that cannot be built, or whose pixels cannot be read as RGBA-8,
//! raises `Eikopixel::LossError` carrying the `Eikopixel::LossReport`;
//! malformed argument values raise `TypeError` / `ArgumentError` in the usual
//! Ruby way.

use std::borrow::Cow;
use std::cell::RefCell;
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};

use eikopixel::{
    ColorSpace as CoreColorSpace, ColorType as CoreColorType, LossReport as CoreLossReport,
    PaletteEntry as CorePaletteEntry, Surface as CoreSurface,
};
use magnus::{
    function, method,
    prelude::*,
    scan_args::{get_kwargs, scan_args},
    typed_data::Obj,
    Error, ExceptionClass, Integer, RArray, RHash, RString, Ruby, Symbol, Value,
};

// ---------------------------------------------------------------------------
// Error helpers
// ---------------------------------------------------------------------------

/// The `Eikopixel::LossError` class, or `StandardError` if someone removed
/// the constant.
fn loss_error_class(ruby: &Ruby) -> ExceptionClass {
    ruby.define_module("Eikopixel")
        .and_then(|module| module.const_get::<_, ExceptionClass>("LossError"))
        .unwrap_or_else(|_| ruby.exception_standard_error())
}

/// A `LossReport` raised as `Eikopixel::LossError`, carrying the report.
fn loss_error(ruby: &Ruby, report: CoreLossReport) -> Error {
    let message = report.to_string();
    let class = loss_error_class(ruby);
    let report_object = ruby.obj_wrap(LossReport::from_core(report));
    match class.new_instance((ruby.str_new(&message), report_object)) {
        Ok(exception) => Error::from(exception),
        Err(error) => error,
    }
}

fn type_error(ruby: &Ruby, message: impl Into<Cow<'static, str>>) -> Error {
    Error::new(ruby.exception_type_error(), message)
}

fn arg_error(ruby: &Ruby, message: impl Into<Cow<'static, str>>) -> Error {
    Error::new(ruby.exception_arg_error(), message)
}

// ---------------------------------------------------------------------------
// Argument coercion
// ---------------------------------------------------------------------------

/// A String or Symbol, as a Ruby UTF-8 String.
fn coerce_string(ruby: &Ruby, value: Value, name: &str) -> Result<String, Error> {
    if let Some(s) = RString::from_value(value) {
        return s.to_string();
    }
    if let Some(sym) = Symbol::from_value(value) {
        return Ok(sym.name()?.into_owned());
    }
    Err(type_error(ruby, format!("{name} must be a String or Symbol")))
}

/// `None` for an omitted or `nil` keyword value.
fn non_nil(value: Option<Value>) -> Option<Value> {
    value.filter(|v| !v.is_nil())
}

fn integer_arg(ruby: &Ruby, value: Value, name: &str) -> Result<Integer, Error> {
    Integer::try_convert(value).map_err(|_| type_error(ruby, format!("{name} must be an Integer")))
}

fn u8_arg(ruby: &Ruby, value: Value, name: &str) -> Result<u8, Error> {
    let n = integer_arg(ruby, value, name)?.to_i64()?;
    u8::try_from(n).map_err(|_| arg_error(ruby, format!("{name} must be an Integer in 0..255")))
}

fn u32_arg(ruby: &Ruby, value: Value, name: &str) -> Result<u32, Error> {
    let n = integer_arg(ruby, value, name)?.to_i64()?;
    u32::try_from(n)
        .map_err(|_| arg_error(ruby, format!("{name} must be an Integer in 0..4294967295")))
}

fn usize_arg(ruby: &Ruby, value: Value, name: &str) -> Result<usize, Error> {
    let n = integer_arg(ruby, value, name)?.to_i64()?;
    usize::try_from(n)
        .map_err(|_| arg_error(ruby, format!("{name} must be a non-negative Integer")))
}

/// The raw bytes of a String (copied immediately) or an Array of Integers
/// in 0..255.
fn byte_content(ruby: &Ruby, value: Value, name: &str) -> Result<Vec<u8>, Error> {
    if let Some(string) = RString::from_value(value) {
        // Copy the bytes; no Ruby call happens while the slice is borrowed.
        return Ok(unsafe { string.as_slice().to_vec() });
    }
    if let Some(array) = RArray::from_value(value) {
        let mut bytes = Vec::with_capacity(array.len());
        for index in 0..array.len() {
            let item: Value = array.entry(index as isize)?;
            let number = integer_arg(ruby, item, name)?.to_i64()?;
            let byte = u8::try_from(number)
                .map_err(|_| arg_error(ruby, format!("{name} must contain Integers in 0..255")))?;
            bytes.push(byte);
        }
        return Ok(bytes);
    }
    Err(type_error(
        ruby,
        format!("{name} must be a String or an Array of byte Integers"),
    ))
}

/// A String or Symbol reduced to its lower-case letters and digits, so that
/// `:gray_alpha8`, `"gray_alpha8"` and `"GrayAlpha8"` all name the same variant.
fn normalized_name(text: &str) -> String {
    text.chars()
        .filter(|character| *character != '_' && *character != '-')
        .flat_map(char::to_lowercase)
        .collect()
}

fn color_type_name(color_type: CoreColorType) -> &'static str {
    match color_type {
        CoreColorType::Rgba8 => "rgba8",
        CoreColorType::Rgb8 => "rgb8",
        CoreColorType::Indexed8 => "indexed8",
        CoreColorType::Gray8 => "gray8",
        CoreColorType::GrayAlpha8 => "gray_alpha8",
    }
}

fn color_type_code(color_type: CoreColorType) -> u8 {
    match color_type {
        CoreColorType::Rgba8 => 1,
        CoreColorType::Rgb8 => 2,
        CoreColorType::Indexed8 => 3,
        CoreColorType::Gray8 => 4,
        CoreColorType::GrayAlpha8 => 5,
    }
}

fn parse_color_type(ruby: &Ruby, value: Value, name: &str) -> Result<CoreColorType, Error> {
    let text = coerce_string(ruby, value, name)?;
    match normalized_name(&text).as_str() {
        "rgba8" => Ok(CoreColorType::Rgba8),
        "rgb8" => Ok(CoreColorType::Rgb8),
        "indexed8" => Ok(CoreColorType::Indexed8),
        "gray8" => Ok(CoreColorType::Gray8),
        "grayalpha8" => Ok(CoreColorType::GrayAlpha8),
        _ => Err(arg_error(
            ruby,
            format!(
                "unknown {name} {text:?} \
                 (expected :rgba8, :rgb8, :indexed8, :gray8 or :gray_alpha8)"
            ),
        )),
    }
}

fn color_space_name(color_space: CoreColorSpace) -> &'static str {
    match color_space {
        CoreColorSpace::Srgb => "srgb",
        CoreColorSpace::Unspecified => "unspecified",
    }
}

fn color_space_code(color_space: CoreColorSpace) -> u8 {
    match color_space {
        CoreColorSpace::Srgb => 1,
        CoreColorSpace::Unspecified => 2,
    }
}

fn parse_color_space(ruby: &Ruby, value: Value, name: &str) -> Result<CoreColorSpace, Error> {
    let text = coerce_string(ruby, value, name)?;
    match normalized_name(&text).as_str() {
        "srgb" => Ok(CoreColorSpace::Srgb),
        "unspecified" => Ok(CoreColorSpace::Unspecified),
        _ => Err(arg_error(
            ruby,
            format!("unknown {name} {text:?} (expected :srgb or :unspecified)"),
        )),
    }
}

/// An Array of `Eikopixel::PaletteEntry`; `nil` is the empty palette.
fn parse_palette(ruby: &Ruby, value: Value) -> Result<Vec<CorePaletteEntry>, Error> {
    let array = RArray::from_value(value)
        .ok_or_else(|| type_error(ruby, "palette must be an Array of Eikopixel::PaletteEntry"))?;
    let mut palette = Vec::with_capacity(array.len());
    for index in 0..array.len() {
        let item: Value = array.entry(index as isize)?;
        let entry = Obj::<PaletteEntry>::try_convert(item).map_err(|_| {
            type_error(
                ruby,
                format!("palette[{index}] must be a Eikopixel::PaletteEntry"),
            )
        })?;
        palette.push(entry.inner);
    }
    Ok(palette)
}

// ---------------------------------------------------------------------------
// Eikopixel::Surface — the format-free raster surface
// ---------------------------------------------------------------------------

/// A decoded, format-free pixel surface: the pixel layout, colour space,
/// palette and row-major pixel buffer of a raster image.
#[magnus::wrap(class = "Eikopixel::Surface", free_immediately, size)]
struct Surface {
    inner: CoreSurface,
}

impl Surface {
    /// `Eikopixel::Surface.new(width:, height:, stride:, pixels:, palette: [],
    /// color_type: :rgba8, color_space: :srgb) -> Eikopixel::Surface`
    ///
    /// Builds a surface from its fields. `pixels` is the row-major pixel
    /// buffer (a binary String or an Array of byte Integers) and `palette` an
    /// Array of `Eikopixel::PaletteEntry` (used when `color_type` is
    /// `:indexed8`). `color_type` and `color_space` accept the Symbols
    /// `Eikopixel::ColorType` and `Eikopixel::ColorSpace` name, or the Rust
    /// variant names as Strings.
    fn new(ruby: &Ruby, args: &[Value]) -> Result<Surface, Error> {
        let args = scan_args::<(), (), (), (), RHash, ()>(args)?;
        let kw = get_kwargs::<
            _,
            (Value, Value, Value, Value),
            (Option<Value>, Option<Value>, Option<Value>),
            (),
        >(
            args.keywords,
            &["width", "height", "stride", "pixels"],
            &["palette", "color_type", "color_space"],
        )?;
        let (width_value, height_value, stride_value, pixels_value) = kw.required;
        let (palette_value, color_type_value, color_space_value) = kw.optional;

        let width = u32_arg(ruby, width_value, "width")?;
        let height = u32_arg(ruby, height_value, "height")?;
        let stride = usize_arg(ruby, stride_value, "stride")?;
        let pixels = byte_content(ruby, pixels_value, "pixels")?;
        let palette = match non_nil(palette_value) {
            Some(value) => parse_palette(ruby, value)?,
            None => Vec::new(),
        };
        let color_type = match non_nil(color_type_value) {
            Some(value) => parse_color_type(ruby, value, "color_type")?,
            None => CoreColorType::Rgba8,
        };
        let color_space = match non_nil(color_space_value) {
            Some(value) => parse_color_space(ruby, value, "color_space")?,
            None => CoreColorSpace::Srgb,
        };
        Ok(Surface {
            inner: CoreSurface {
                width,
                height,
                stride,
                pixels,
                palette,
                color_type,
                color_space,
            },
        })
    }

    /// `Eikopixel::Surface.from_rgba8(width, height, pixels) -> Eikopixel::Surface`
    ///
    /// Builds a tightly packed RGBA-8 surface. Raises `Eikopixel::LossError`
    /// when the pixel buffer length is not `width * height * 4` bytes.
    fn from_rgba8(ruby: &Ruby, args: &[Value]) -> Result<Surface, Error> {
        let args = scan_args::<(Value, Value, Value), (), (), (), (), ()>(args)?;
        let (width_value, height_value, pixels_value) = args.required;
        let width = u32_arg(ruby, width_value, "width")?;
        let height = u32_arg(ruby, height_value, "height")?;
        let pixels = byte_content(ruby, pixels_value, "pixels")?;
        match CoreSurface::from_rgba8(width, height, pixels) {
            Ok(inner) => Ok(Surface { inner }),
            Err(report) => Err(loss_error(ruby, report)),
        }
    }

    /// Surface width in pixels.
    fn width(&self) -> u32 {
        self.inner.width
    }

    /// Surface height in pixels.
    fn height(&self) -> u32 {
        self.inner.height
    }

    /// Bytes between the starts of consecutive rows in `pixels`.
    fn stride(&self) -> usize {
        self.inner.stride
    }

    /// The row-major pixel buffer as a binary String (ASCII-8BIT).
    fn pixels(ruby: &Ruby, rb_self: &Surface) -> RString {
        ruby.str_from_slice(&rb_self.inner.pixels)
    }

    /// The palette entries as `Eikopixel::PaletteEntry` objects; empty when
    /// `color_type` is not `:indexed8`.
    fn palette(ruby: &Ruby, rb_self: &Surface) -> Result<RArray, Error> {
        let array = ruby.ary_new_capa(rb_self.inner.palette.len());
        for entry in &rb_self.inner.palette {
            array.push(PaletteEntry { inner: *entry })?;
        }
        Ok(array)
    }

    /// Pixel layout: `:rgba8`, `:rgb8`, `:indexed8`, `:gray8` or
    /// `:gray_alpha8` (the `Eikopixel::ColorType` constants).
    fn color_type(ruby: &Ruby, rb_self: &Surface) -> Symbol {
        ruby.to_symbol(color_type_name(rb_self.inner.color_type))
    }

    /// Colour space: `:srgb` or `:unspecified` (the `Eikopixel::ColorSpace`
    /// constants).
    fn color_space(ruby: &Ruby, rb_self: &Surface) -> Symbol {
        ruby.to_symbol(color_space_name(rb_self.inner.color_space))
    }

    /// The tightly packed RGBA-8 pixel bytes (ASCII-8BIT). Raises
    /// `Eikopixel::LossError` when the surface is not RGBA-8 or its stride and
    /// pixel buffer do not match its extent.
    fn rgba8_pixels(ruby: &Ruby, rb_self: &Surface) -> Result<RString, Error> {
        match rb_self.inner.rgba8_pixels() {
            Ok(bytes) => Ok(ruby.str_from_slice(bytes)),
            Err(report) => Err(loss_error(ruby, report)),
        }
    }

    /// Two surfaces are equal when their fields are equal.
    fn eq(&self, other: Value) -> bool {
        Obj::<Surface>::try_convert(other)
            .map(|other| other.inner == self.inner)
            .unwrap_or(false)
    }

    fn eql(&self, other: Value) -> bool {
        self.eq(other)
    }

    fn hash(rb_self: &Surface) -> u64 {
        let mut hasher = DefaultHasher::new();
        surface_hash_parts(&rb_self.inner).hash(&mut hasher);
        hasher.finish()
    }

    fn inspect(&self) -> String {
        format!(
            "#<Eikopixel::Surface width={} height={} stride={} color_type={} color_space={}>",
            self.inner.width,
            self.inner.height,
            self.inner.stride,
            color_type_name(self.inner.color_type),
            color_space_name(self.inner.color_space)
        )
    }
}

fn surface_hash_parts(surface: &CoreSurface) -> Vec<u8> {
    let mut parts = Vec::with_capacity(surface.pixels.len() + surface.palette.len() * 4 + 32);
    parts.extend_from_slice(&surface.width.to_le_bytes());
    parts.extend_from_slice(&surface.height.to_le_bytes());
    parts.extend_from_slice(&(surface.stride as u64).to_le_bytes());
    parts.extend_from_slice(&surface.pixels);
    for entry in &surface.palette {
        parts.extend_from_slice(&[entry.red, entry.green, entry.blue, entry.alpha]);
    }
    parts.push(color_type_code(surface.color_type));
    parts.push(color_space_code(surface.color_space));
    parts
}

// ---------------------------------------------------------------------------
// Eikopixel::PaletteEntry — one palette entry, in channel order
// ---------------------------------------------------------------------------

/// A palette entry: red, green, blue and alpha, each 0..255.
#[magnus::wrap(class = "Eikopixel::PaletteEntry", free_immediately, size)]
#[derive(Clone, Copy)]
struct PaletteEntry {
    inner: CorePaletteEntry,
}

impl PaletteEntry {
    /// `Eikopixel::PaletteEntry.new(red, green, blue, alpha) -> Eikopixel::PaletteEntry`
    fn new(ruby: &Ruby, args: &[Value]) -> Result<PaletteEntry, Error> {
        let args = scan_args::<(Value, Value, Value, Value), (), (), (), (), ()>(args)?;
        let (red, green, blue, alpha) = args.required;
        Ok(PaletteEntry {
            inner: CorePaletteEntry {
                red: u8_arg(ruby, red, "red")?,
                green: u8_arg(ruby, green, "green")?,
                blue: u8_arg(ruby, blue, "blue")?,
                alpha: u8_arg(ruby, alpha, "alpha")?,
            },
        })
    }

    /// The red channel (0..255).
    fn red(&self) -> u8 {
        self.inner.red
    }

    /// The green channel (0..255).
    fn green(&self) -> u8 {
        self.inner.green
    }

    /// The blue channel (0..255).
    fn blue(&self) -> u8 {
        self.inner.blue
    }

    /// The alpha channel (0..255).
    fn alpha(&self) -> u8 {
        self.inner.alpha
    }

    fn eq(&self, other: Value) -> bool {
        Obj::<PaletteEntry>::try_convert(other)
            .map(|other| other.inner == self.inner)
            .unwrap_or(false)
    }

    fn eql(&self, other: Value) -> bool {
        self.eq(other)
    }

    fn hash(&self) -> u64 {
        let mut hasher = DefaultHasher::new();
        [
            self.inner.red,
            self.inner.green,
            self.inner.blue,
            self.inner.alpha,
        ]
        .hash(&mut hasher);
        hasher.finish()
    }

    fn inspect(&self) -> String {
        format!(
            "#<Eikopixel::PaletteEntry red={} green={} blue={} alpha={}>",
            self.inner.red, self.inner.green, self.inner.blue, self.inner.alpha
        )
    }
}

// ---------------------------------------------------------------------------
// Eikopixel::LossReport — what a projection lost or refused
// ---------------------------------------------------------------------------

/// The report a projection carries: empty when faithful, one message per loss
/// when loud. It doubles as the projection error: a projection that cannot
/// run answers with a report whose message explains the failure.
#[magnus::wrap(class = "Eikopixel::LossReport", free_immediately, size)]
struct LossReport {
    inner: RefCell<CoreLossReport>,
}

impl LossReport {
    fn from_core(report: CoreLossReport) -> Self {
        LossReport {
            inner: RefCell::new(report),
        }
    }

    /// `Eikopixel::LossReport.new -> Eikopixel::LossReport` — the empty,
    /// faithful report.
    fn new() -> Self {
        LossReport::from_core(CoreLossReport::new())
    }

    /// `Eikopixel::LossReport.single(loss) -> Eikopixel::LossReport` — a
    /// report holding one loss message.
    fn single(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let loss = coerce_string(ruby, value, "loss")?;
        Ok(LossReport::from_core(CoreLossReport::single(loss)))
    }

    /// Appends one loss message to the report.
    fn push(ruby: &Ruby, rb_self: &LossReport, value: Value) -> Result<(), Error> {
        let loss = coerce_string(ruby, value, "loss")?;
        rb_self.inner.borrow_mut().push(loss);
        Ok(())
    }

    /// Whether the projection was faithful (no recorded losses).
    fn faithful(&self) -> bool {
        self.inner.borrow().is_faithful()
    }

    /// The recorded loss messages in order.
    fn losses(ruby: &Ruby, rb_self: &LossReport) -> Result<RArray, Error> {
        let report = rb_self.inner.borrow();
        let array = ruby.ary_new_capa(report.losses().len());
        for loss in report.losses() {
            array.push(ruby.str_new(loss))?;
        }
        Ok(array)
    }

    /// The recorded loss messages in order (the crate's consuming
    /// `into_losses`; in Ruby `losses` returns a fresh Array as well).
    fn into_losses(ruby: &Ruby, rb_self: &LossReport) -> Result<RArray, Error> {
        Self::losses(ruby, rb_self)
    }

    /// The human-readable report: `"no loss"` when faithful, otherwise the
    /// messages joined by `"; "`.
    fn to_s(&self) -> String {
        self.inner.borrow().to_string()
    }

    fn eq(&self, other: Value) -> bool {
        Obj::<LossReport>::try_convert(other)
            .map(|other| *other.inner.borrow() == *self.inner.borrow())
            .unwrap_or(false)
    }

    fn eql(&self, other: Value) -> bool {
        self.eq(other)
    }

    fn hash(rb_self: &LossReport) -> u64 {
        let mut hasher = DefaultHasher::new();
        rb_self.inner.borrow().losses().hash(&mut hasher);
        hasher.finish()
    }

    fn inspect(&self) -> String {
        let report = self.inner.borrow();
        if report.is_faithful() {
            return "#<Eikopixel::LossReport faithful>".to_string();
        }
        format!("#<Eikopixel::LossReport [{}]>", report.losses().join("; "))
    }
}

// ---------------------------------------------------------------------------
// Extension init
// ---------------------------------------------------------------------------

/// Declares the extension Ractor-safe.
///
/// The crate keeps no `static`, `OnceLock`, `Mutex` or thread-local state:
/// every method is a pure function over its arguments or over the model data
/// owned by the wrapped object. The `RefCell` inside `LossReport` is
/// per-object interior mutability for its `push` method, and an instance is
/// reachable from one Ractor only (typed data is never shareable, so it is
/// never passed between Ractors). Marking the extension safe therefore
/// exposes no shared mutable state.
///
/// CRuby gates extension methods behind this flag by default; magnus 0.9 does
/// not expose `RB_EXT_RACTOR_SAFE`, so the rb-sys binding is called directly.
/// It has to run before the first `define_method`-family call of the init.
/// The symbol is in every Ruby this gem supports (it ships since 3.0).
fn declare_ractor_safe() {
    unsafe { rb_sys::rb_ext_ractor_safe(true) };
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    declare_ractor_safe();

    let eikopixel = ruby.define_module("Eikopixel")?;

    let color_type = eikopixel.define_module("ColorType")?;
    for variant in [
        CoreColorType::Rgba8,
        CoreColorType::Rgb8,
        CoreColorType::Indexed8,
        CoreColorType::Gray8,
        CoreColorType::GrayAlpha8,
    ] {
        let constant = color_type_name(variant).to_uppercase();
        color_type.const_set(constant, ruby.to_symbol(color_type_name(variant)))?;
    }

    let color_space = eikopixel.define_module("ColorSpace")?;
    for variant in [CoreColorSpace::Srgb, CoreColorSpace::Unspecified] {
        let constant = color_space_name(variant).to_uppercase();
        color_space.const_set(constant, ruby.to_symbol(color_space_name(variant)))?;
    }

    let surface = eikopixel.define_class("Surface", ruby.class_object())?;
    let palette_entry = eikopixel.define_class("PaletteEntry", ruby.class_object())?;
    let loss_report = eikopixel.define_class("LossReport", ruby.class_object())?;

    surface.define_singleton_method("new", function!(Surface::new, -1))?;
    surface.define_singleton_method("from_rgba8", function!(Surface::from_rgba8, -1))?;
    surface.define_method("width", method!(Surface::width, 0))?;
    surface.define_method("height", method!(Surface::height, 0))?;
    surface.define_method("stride", method!(Surface::stride, 0))?;
    surface.define_method("pixels", method!(Surface::pixels, 0))?;
    surface.define_method("palette", method!(Surface::palette, 0))?;
    surface.define_method("color_type", method!(Surface::color_type, 0))?;
    surface.define_method("color_space", method!(Surface::color_space, 0))?;
    surface.define_method("rgba8_pixels", method!(Surface::rgba8_pixels, 0))?;
    surface.define_method("==", method!(Surface::eq, 1))?;
    surface.define_method("eql?", method!(Surface::eql, 1))?;
    surface.define_method("hash", method!(Surface::hash, 0))?;
    surface.define_method("inspect", method!(Surface::inspect, 0))?;

    palette_entry.define_singleton_method("new", function!(PaletteEntry::new, -1))?;
    palette_entry.define_method("red", method!(PaletteEntry::red, 0))?;
    palette_entry.define_method("green", method!(PaletteEntry::green, 0))?;
    palette_entry.define_method("blue", method!(PaletteEntry::blue, 0))?;
    palette_entry.define_method("alpha", method!(PaletteEntry::alpha, 0))?;
    palette_entry.define_method("==", method!(PaletteEntry::eq, 1))?;
    palette_entry.define_method("eql?", method!(PaletteEntry::eql, 1))?;
    palette_entry.define_method("hash", method!(PaletteEntry::hash, 0))?;
    palette_entry.define_method("inspect", method!(PaletteEntry::inspect, 0))?;

    loss_report.define_singleton_method("new", function!(LossReport::new, 0))?;
    loss_report.define_singleton_method("single", function!(LossReport::single, 1))?;
    loss_report.define_method("push", method!(LossReport::push, 1))?;
    loss_report.define_method("faithful?", method!(LossReport::faithful, 0))?;
    loss_report.define_method("losses", method!(LossReport::losses, 0))?;
    loss_report.define_method("into_losses", method!(LossReport::into_losses, 0))?;
    loss_report.define_method("to_s", method!(LossReport::to_s, 0))?;
    loss_report.define_method("==", method!(LossReport::eq, 1))?;
    loss_report.define_method("eql?", method!(LossReport::eql, 1))?;
    loss_report.define_method("hash", method!(LossReport::hash, 0))?;
    loss_report.define_method("inspect", method!(LossReport::inspect, 0))?;

    Ok(())
}
