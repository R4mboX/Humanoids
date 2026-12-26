use anyhow::{Context, Result};
use fontdue::Font;
use minifb::{Key, KeyRepeat, MouseButton, MouseMode, Window, WindowOptions};
use std::io::Cursor;

const WIDTH: usize = 844;
const HEIGHT: usize = 458;
const SKY: usize = 250;
const INK: u32 = 0xf6f5ff;
const MUTE: u32 = 0xb7c1dc;
const GOLD: u32 = 0xffd485;
const NIGHT: u32 = 0x141b30;
const EDGE: u32 = 0x374360;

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
    pub server: Option<bool>,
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
    keyboard: bool,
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
// Keep secondary controls in place as network results arrive.
fn fitted(font: &Font, text: &str, size: u16, max: usize) -> u16 {
    (11..=size)
        .rev()
        .find(|px| width(font, text, *px as f32) <= max)
        .unwrap_or(11)
}

fn button(i: usize, action: Action) -> (usize, usize, usize, usize) {
    match action {
        Action::Shortcut => (600, 382, 208, 43),
        Action::Retry if i > 0 => (431, 382, 157, 43),
        Action::Play if i > 0 => (306, 382, 113, 43),
        _ => (600, 270, 208, 56),
    }
}

impl Display {
    pub fn new() -> Result<Self> {
        let mut window = Window::new(
            crate::tr("launcher.title"),
            WIDTH,
            HEIGHT,
            WindowOptions::default(),
        )?;
        window.set_target_fps(30);
        let font = |data: &'static [u8]| {
            Font::from_bytes(data, Default::default())
                .ok()
                .context(crate::tr("launcher.font"))
        };
        let mut app = Self {
            window,
            font: font(include_bytes!("../../godot/ui/art/manrope.ttf"))?,
            heading: font(include_bytes!("../../godot/ui/art/space-grotesk.ttf"))?,
            pixels: vec![NIGHT; WIDTH * HEIGHT],
            focus: 0,
            keyboard: false,
            mouse: None,
            pressed: false,
            last: None,
        };
        let mut image = image_webp::WebPDecoder::new(Cursor::new(include_bytes!(
            "../../godot/ui/art/night.webp"
        )))?;
        let mut landscape = vec![
            0;
            image
                .output_buffer_size()
                .context(crate::tr("launcher.image_large"))?
        ];
        image.read_image(&mut landscape)?;
        let (w, h) = image.dimensions();
        anyhow::ensure!(
            h as usize * WIDTH >= (SKY + 12) * w as usize,
            crate::tr("launcher.image_small")
        );
        let stride = if image.has_alpha() { 4 } else { 3 };
        for y in 0..SKY {
            for x in 0..WIDTH {
                let off =
                    ((y + 12) * w as usize / WIDTH * w as usize + x * w as usize / WIDTH) * stride;
                let rgb =
                    u32::from_be_bytes([0, landscape[off], landscape[off + 1], landscape[off + 2]]);
                let shade = (198u32.saturating_sub(x as u32 * 2 / 5)).max(8);
                let fade = y.saturating_sub(190) * 255 / (SKY - 191);
                app.pixels[y * WIDTH + x] = blend(blend(rgb, NIGHT, shade), NIGHT, fade as u32);
            }
        }
        app.rect(37, 68, 32, 3, GOLD);
        app.text(81, 75, "L I C H T T A L", 15, GOLD, true);
        app.logo();
        let badge = crate::tr("launcher.badge").replace("{version}", crate::VERSION);
        let size = (width(&app.heading, &badge, 14.) + 28).min(480);
        app.rect(WIDTH - 26 - size, 23, size, 31, 0x19213b);
        app.text(WIDTH - 12 - size, 44, &badge, 14, INK, true);
        Ok(app)
    }

    fn logo(&mut self) {
        // Use the same pixel grid as the website and Godot, with a dark outline and a raised face.
        let mut x = 38;
        for (i, glyph) in include_str!("../../art/title.txt").lines().enumerate() {
            let (face, side) = if i == 0 {
                (GOLD, 0xb96131)
            } else {
                (0xfff9e8, 0xa18ba0)
            };
            for layer in 0..3 {
                for (y, row) in glyph.split_whitespace().enumerate() {
                    for (j, cell) in row.bytes().enumerate() {
                        if cell != b'1' {
                            continue;
                        }
                        let left = x + j * 7;
                        let top = 103 + y * 7;
                        let (inset, offset, size, color) = match layer {
                            0 => (3, 0, 13, 0x15162b),
                            1 => (0, 4, 7, side),
                            _ => (0, 0, 7, face),
                        };
                        for dy in 0..size {
                            let start = (top + offset + dy - inset) * WIDTH + left - inset;
                            self.pixels[start..start + size].fill(color);
                        }
                    }
                }
            }
            x += (glyph.split_whitespace().next().unwrap().len() + 1) * 7;
        }
    }

    fn fit(&mut self, x: usize, base: usize, text: &str, size: u16, color: u32, bold: bool) {
        let font = if bold { &self.heading } else { &self.font };
        let size = fitted(font, text, size, 522);
        let mut line = String::new();
        let mut used = 0.;
        for c in text.chars() {
            used += font.metrics(c, size as f32).advance_width;
            if used > 522. {
                line.push('…');
                break;
            }
            line.push(c);
        }
        self.text(x, base, &line, size, color, bold);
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
                // The variable fonts render at their lightest weight in fontdue.
                // Add a fractional stroke for legibility on low-DPI displays.
                let extra = if bold { 175 } else { 85 };
                self.pixels[pos + 1] =
                    blend(self.pixels[pos + 1], color, alpha as u32 * extra / 255);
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
    fn icon(&mut self, action: Action, left: usize, top: usize, color: u32) {
        let rows: [u8; 8] = match action {
            Action::Install => [24, 24, 24, 90, 60, 24, 0, 126],
            Action::Play => [128, 224, 248, 254, 254, 248, 224, 128],
            Action::Shortcut => [255, 129, 129, 129, 129, 255, 24, 126],
            Action::Retry => [60, 67, 135, 143, 128, 129, 66, 60],
            Action::Cancel | Action::Exit => [0, 66, 36, 24, 24, 36, 66, 0],
        };
        for (y, row) in rows.iter().enumerate() {
            for x in 0..8 {
                if row & (128 >> x) != 0 {
                    for dy in 0..2 {
                        let start = (top + 2 * y + dy) * WIDTH + left + 2 * x;
                        self.pixels[start..start + 2].fill(color);
                    }
                }
            }
        }
    }

    fn render(&mut self, v: &View) {
        self.pixels[WIDTH * SKY..].fill(NIGHT);
        let (dot, label) = match v.server {
            Some(true) => (0x78edc4, crate::tr("launcher.online")),
            Some(false) => (0xffb49e, crate::tr("launcher.unreachable")),
            None => (GOLD, crate::tr("launcher.probing")),
        };
        self.rect(
            36,
            182,
            (width(&self.font, label, 15.) + 52).clamp(218, 740),
            32,
            0x19213b,
        );
        self.rect(49, 193, 10, 10, dot);
        self.text(70, 203, label, 15, INK, false);
        self.fit(36, 292, &v.status, 25, INK, true);
        self.fit(36, 321, &v.detail, 16, MUTE, false);
        if let Some(percent) = v.percent {
            self.rect(36, 343, 772, 6, EDGE);
            self.rect(36, 343, 772 * percent.min(100) / 100, 6, GOLD);
        } else {
            self.rect(36, 353, 772, 1, EDGE);
        }
        for (x, label, value) in [
            (36, crate::tr("launcher.installed"), &v.active),
            (174, crate::tr("launcher.latest"), &v.latest),
        ] {
            self.text(
                x,
                393,
                label,
                fitted(&self.font, label, 14, 106),
                MUTE,
                false,
            );
            self.text(x, 421, value, 21, INK, true);
        }
        self.rect(145, 382, 1, 44, EDGE);
        for (i, &(action, label)) in v.buttons.iter().enumerate() {
            let (x, y, w, h) = button(i, action);
            let primary = h == 56 && action != Action::Cancel;
            let focused = i == self.focus;
            let hover = self
                .mouse
                .is_some_and(|(mx, my)| (x..x + w).contains(&mx) && (y..y + h).contains(&my));
            if focused && self.keyboard {
                self.rect(x - 4, y - 4, w + 8, h + 8, 0xc0adff);
                self.rect(x - 2, y - 2, w + 4, h + 4, NIGHT);
            }
            let fg = if primary { NIGHT } else { INK };
            let bg = match (primary, hover) {
                (true, true) => 0xffe3a8,
                (true, false) => GOLD,
                (false, true) => 0x344465,
                (false, false) => 0x202c47,
            };
            self.rect(x, y, w, h, if primary { 0xbc8141 } else { EDGE });
            if primary {
                self.rect(x, y, w, h - 3, bg);
            } else {
                self.rect(x + 1, y + 1, w - 2, h - 2, bg);
            }
            let font = fitted(&self.heading, label, if primary { 19 } else { 15 }, w - 35);
            let offset = w.saturating_sub(width(&self.heading, label, font as f32) + 27) / 2;
            let center = y + h / 2 - usize::from(primary);
            self.icon(
                action,
                x + offset,
                center - 8,
                if primary { fg } else { 0xbcb2fb },
            );
            self.text(
                x + offset + 27,
                center + font as usize / 3,
                label,
                font,
                fg,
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
        let keyboard = self.keyboard;
        if key(Key::Tab) || key(Key::Right) || key(Key::Left) {
            self.keyboard = true;
        }
        if key(Key::Tab) || key(Key::Right) {
            self.focus = (self.focus + 1) % n;
        }
        if key(Key::Left) {
            self.focus = (self.focus + n - 1) % n;
        }
        let mouse = win
            .get_mouse_pos(MouseMode::Discard)
            .map(|p| (p.0 as usize, p.1 as usize));
        let hit_test = |point: Option<(usize, usize)>| {
            point.and_then(|(x, y)| {
                v.buttons.iter().enumerate().position(|(i, b)| {
                    let (left, top, w, h) = button(i, b.0);
                    (left..left + w).contains(&x) && (top..top + h).contains(&y)
                })
            })
        };
        let hit = hit_test(mouse);
        let hover_changed = hit != hit_test(self.mouse);
        if (mouse != self.mouse || click)
            && let Some(i) = hit
        {
            self.focus = i;
            self.keyboard = false;
        }
        self.mouse = mouse;
        let action = if click && hit.is_some() || key(Key::Enter) || key(Key::Space) {
            v.buttons.get(self.focus).map(|b| b.0)
        } else {
            None
        };
        if hover_changed
            || keyboard != self.keyboard
            || old != self.focus
            || self.last.as_ref() != Some(&v)
        {
            self.render(&v);
            self.last = Some(v);
        }
        self.window
            .update_with_buffer(&self.pixels, WIDTH, HEIGHT)?;
        Ok(action)
    }
}
