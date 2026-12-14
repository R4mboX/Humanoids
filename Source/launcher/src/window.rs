use anyhow::{Context, Result};
use fontdue::Font;
use minifb::{Key, KeyRepeat, MouseButton, MouseMode, Window, WindowOptions};
use std::io::Cursor;

const WIDTH: usize = 800;
const HEIGHT: usize = 530;
const INK: u32 = 0x163a36;
const MUTE: u32 = 0x476761;
const GREEN: u32 = 0x196254;
const PAPER: u32 = 0xfcf9ee;
const MINT: u32 = 0xdcece1;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    Install,
    Play,
    Retry,
    Shortcut,
    Cancel,
    Exit,
}

#[derive(Default, PartialEq)]
pub struct View {
    pub active: String,
    pub latest: String,
    pub notes: String,
    pub status: String,
    pub detail: String,
    pub percent: Option<usize>,
    pub buttons: Vec<(Action, &'static str)>,
}

pub struct Display {
    window: Window,
    font: Font,
    heading: Font,
    pixels: Vec<u32>,
    focus: usize,
    mouse: Option<(usize, usize)>,
    pressed: bool,
    last: Option<View>,
}
fn blend(a: u32, b: u32, weight: u32) -> u32 {
    let part = |shift: u32| {
        ((((a >> shift) & 255) * (255 - weight) + ((b >> shift) & 255) * weight) / 255) << shift
    };
    part(0) | part(8) | part(16)
}
fn width(font: &Font, text: &str, px: f32) -> usize {
    text.chars()
        .map(|c| font.metrics(c, px).advance_width)
        .sum::<f32>()
        .ceil() as usize
}
fn button(i: usize) -> (usize, usize) {
    [(28, 186), (224, 159), (393, 161), (564, 208)][i]
}
impl Display {
    pub fn new() -> Result<Self> {
        let mut window = Window::new(
            "Humanoids · Launcher",
            WIDTH,
            HEIGHT,
            WindowOptions::default(),
        )?;
        window.set_target_fps(30);
        let font = |data: &'static [u8]| {
            Font::from_bytes(data, Default::default())
                .ok()
                .context("Schrift fehlt")
        };
        let mut app = Self {
            window,
            font: font(include_bytes!("../../godot/ui/art/manrope.ttf"))?,
            heading: font(include_bytes!("../../godot/ui/art/space-grotesk.ttf"))?,
            pixels: vec![PAPER; WIDTH * HEIGHT],
            focus: 0,
            mouse: None,
            pressed: false,
            last: None,
        };
        let mut image = image_webp::WebPDecoder::new(Cursor::new(include_bytes!(
            "../../godot/ui/art/light.webp"
        )))?;
        let mut landscape = vec![0; image.output_buffer_size().context("Titelbild zu groß")?];
        image.read_image(&mut landscape)?;
        let (w, h) = image.dimensions();
        let stride = if image.has_alpha() { 4 } else { 3 };
        for y in 0..172 {
            for x in 0..WIDTH {
                let off =
                    (((y + 133) * h as usize / 450) * w as usize + x * w as usize / WIDTH) * stride;
                let rgb =
                    u32::from_be_bytes([0, landscape[off], landscape[off + 1], landscape[off + 2]]);
                app.pixels[y * WIDTH + x] = blend(
                    rgb,
                    0x0d302f,
                    (212_u32.saturating_sub((x * 2 / 5) as u32)).max(12),
                );
            }
        }
        app.text(30, 53, "L I C H T T A L", 15, 0xffdc90, true);
        app.text(28, 114, "Humanoids", 54, 0xfff7df, true);
        Ok(app)
    }
    fn text(&mut self, left: usize, base: usize, s: &str, size: u16, color: u32, bold: bool) {
        let font = if bold { &self.heading } else { &self.font };
        let mut x = left as f32;
        for c in s.chars() {
            let (m, p) = font.rasterize(c, size as f32);
            let start = x.round() as i32 + m.xmin;
            let top = base as i32 - m.height as i32 - m.ymin;
            if start + m.width as i32 > WIDTH as i32 - 17 {
                break;
            }
            for (i, &alpha) in p.iter().enumerate() {
                if alpha == 0 {
                    continue;
                }
                let pos = ((top + (i / m.width) as i32) as usize) * WIDTH
                    + (start + (i % m.width) as i32) as usize;
                self.pixels[pos] = blend(self.pixels[pos], color, alpha as u32);
            }
            x += m.advance_width;
        }
    }
    fn rect(&mut self, x: usize, y: usize, w: usize, h: usize, c: u32) {
        let r = 9.min(h / 2).min(w / 2);
        for row in 0..h {
            let d = r.saturating_sub(row.min(h - row - 1));
            let inset = r - (r * r - d * d).isqrt();
            let start = (y + row) * WIDTH + x;
            self.pixels[start + inset..start + w - inset].fill(c);
        }
    }
    fn render(&mut self, v: &View) {
        self.pixels[WIDTH * 172..].fill(PAPER);
        for (x, label, value) in [
            (30, "Installiert", &v.active),
            (287, "Verfügbar", &v.latest),
            (557, "Launcher", &crate::VERSION.to_string()),
        ] {
            self.text(x, 204, label, 16, MUTE, false);
            self.text(x, 239, value, 25, INK, true);
        }
        self.rect(28, 257, 744, 1, 0xc3d2c8);
        let mut line = String::new();
        let mut y = 287;
        for word in v.notes.split_whitespace() {
            if width(&self.font, &format!("{line} {word}"), 17.) > 736 {
                if y >= 335 {
                    line.push('…');
                    break;
                }
                self.text(30, y, &line, 17, INK, false);
                line.clear();
                y += 24;
            }
            if !line.is_empty() {
                line.push(' ');
            }
            line.push_str(word);
        }
        self.text(30, y, &line, 17, INK, false);
        self.text(30, 377, &v.status, 18, GREEN, true);
        self.text(30, 404, &v.detail, 16, MUTE, false);
        self.rect(28, 422, 744, 6, MINT);
        if let Some(percent) = v.percent {
            self.rect(28, 422, 744 * percent / 100, 6, 0xc99735);
        }
        for (i, (_, label)) in v.buttons.iter().enumerate() {
            let (x, w) = button(i);
            let focused = i == self.focus;
            if focused {
                self.rect(x - 3, 452, w + 6, 53, 0xe6b653);
            }
            self.rect(x, 455, w, 47, if i == 0 { GREEN } else { MINT });
            let offset = w.saturating_sub(width(&self.heading, label, 16.)) / 2;
            self.text(
                x + offset,
                484,
                label,
                16,
                if i == 0 { PAPER } else { INK },
                true,
            );
        }
    }

    pub fn tick(&mut self, v: View) -> Result<Option<Action>> {
        let win = &self.window;
        if !win.is_open() || win.is_key_pressed(Key::Escape, KeyRepeat::No) {
            return Ok(Some(Action::Exit));
        }
        let pressed = win.get_mouse_down(MouseButton::Left);
        let click = pressed && !self.pressed;
        self.pressed = pressed;
        let old = self.focus;
        if self.last.as_ref().is_none_or(|p| p.buttons != v.buttons) {
            self.focus = 0;
        }
        let n = v.buttons.len().max(1);
        let key = |key| win.is_key_pressed(key, KeyRepeat::No);
        if key(Key::Tab) || key(Key::Right) {
            self.focus = (self.focus + 1) % n;
        }
        if key(Key::Left) {
            self.focus = (self.focus + n - 1) % n;
        }
        let mouse = win
            .get_mouse_pos(MouseMode::Discard)
            .map(|p| (p.0 as usize, p.1 as usize));
        let hit = mouse.and_then(|(x, y)| {
            (0..v.buttons.len()).find(|&i| {
                let (left, w) = button(i);
                (left..left + w).contains(&x) && (455..502).contains(&y)
            })
        });
        if (mouse != self.mouse || click)
            && let Some(i) = hit
        {
            self.focus = i;
        }
        self.mouse = mouse;
        let action = if click && hit.is_some() || key(Key::Enter) || key(Key::Space) {
            v.buttons.get(self.focus).map(|b| b.0)
        } else {
            None
        };
        if old != self.focus || self.last.as_ref() != Some(&v) {
            self.render(&v);
            self.last = Some(v);
        }
        self.window
            .update_with_buffer(&self.pixels, WIDTH, HEIGHT)?;
        Ok(action)
    }
}
