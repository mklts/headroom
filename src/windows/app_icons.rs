//! Extract the first large executable icon on the collector thread. AppIcons
//! caches both hits and misses while a process stays in the visible rows.
use std::os::windows::ffi::OsStrExt;
use std::path::Path;
use std::ptr::null_mut;
use std::sync::Arc;

use gpui::RenderImage;
use image::RgbaImage;
use windows_sys::Win32::Graphics::Gdi::*;
use windows_sys::Win32::UI::{Shell::ExtractIconExW, WindowsAndMessaging::*};

use super::{ICON_PIXELS, render_icon};

pub(super) struct Loader;

impl Loader {
    pub(super) fn new() -> Self {
        Self
    }

    pub(super) fn load(&mut self, _: &str, pids: &[i32]) -> Option<(i32, Arc<RenderImage>)> {
        let (pid, path) = pids
            .iter()
            .find_map(|&pid| Some((pid, crate::tray::executable(pid)?)))?;
        Some((pid, icon(&path)?))
    }
}

fn icon(path: &Path) -> Option<Arc<RenderImage>> {
    let path: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
    let mut handle = null_mut();
    unsafe {
        if ExtractIconExW(path.as_ptr(), 0, &mut handle, null_mut(), 1) != 1 || handle.is_null() {
            return None;
        }
        let image = rasterize(handle);
        DestroyIcon(handle);
        image.map(|pixels| render_icon(pixels, true))
    }
}

fn rasterize(icon: HICON) -> Option<RgbaImage> {
    let edge = ICON_PIXELS as i32;
    let info = BITMAPINFO {
        bmiHeader: BITMAPINFOHEADER {
            biSize: size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: edge,
            biHeight: -edge, // top row first
            biPlanes: 1,
            biBitCount: 32,
            biCompression: BI_RGB,
            ..Default::default()
        },
        ..Default::default()
    };
    unsafe {
        let dc = CreateCompatibleDC(null_mut());
        if dc.is_null() {
            return None;
        }
        let mut bits = null_mut();
        let bitmap = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &mut bits, null_mut(), 0);
        if bitmap.is_null() {
            DeleteDC(dc);
            return None;
        }
        let previous = SelectObject(dc, bitmap);
        let len = (edge * edge * 4) as usize;
        std::ptr::write_bytes(bits.cast::<u8>(), 0, len);
        let ok = !previous.is_null()
            && DrawIconEx(dc, 0, 0, icon, edge, edge, 0, null_mut(), DI_NORMAL) != 0;
        GdiFlush();
        let mut pixels = std::slice::from_raw_parts(bits.cast::<u8>(), len).to_vec();
        SelectObject(dc, previous);
        DeleteObject(bitmap);
        DeleteDC(dc);
        if !ok || pixels.chunks_exact(4).all(|p| p[3] == 0) {
            return None;
        }
        for bgra in pixels.chunks_exact_mut(4) {
            bgra.swap(0, 2);
        }
        RgbaImage::from_raw(ICON_PIXELS, ICON_PIXELS, pixels)
    }
}

#[test]
fn renders_explorer_icon() {
    let root = std::env::var_os("SystemRoot").unwrap();
    assert!(icon(&Path::new(&root).join("explorer.exe")).is_some());
}
