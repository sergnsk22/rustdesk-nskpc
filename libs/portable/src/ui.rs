use native_windows_gui as nwg;
use nwg::NativeUi;
use std::cell::RefCell;

const GIF_DATA: &[u8] = include_bytes!("./res/spin.gif");
const SPLASH_W: i32 = 380;
const SPLASH_H: i32 = 156;
const BG_COLOR: [u8; 3] = [22, 19, 48];
const BORDER_COLOR: [u8; 3] = [92, 82, 178];
const GIF_DELAY: u64 = 50;

#[derive(Default)]
pub struct BasicApp {
    window: nwg::Window,

    border_image: nwg::ImageFrame,
    gif_image: nwg::ImageFrame,

    border_layout: nwg::GridLayout,
    bg_layout: nwg::GridLayout,

    timer: nwg::AnimationTimer,
    decoder: nwg::ImageDecoder,
    gif_index: RefCell<usize>,
    gif_images: RefCell<Vec<nwg::Bitmap>>,
}

impl BasicApp {
    fn exit(&self) {
        self.timer.stop();
        nwg::stop_thread_dispatch();
    }

    fn load_gif(&self) -> Result<(), nwg::NwgError> {
        let image_source = self.decoder.from_stream(GIF_DATA)?;
        for frame_index in 0..image_source.frame_count() {
            let image_data = image_source.frame(frame_index)?;
            let image_data = self
                .decoder
                .resize_image(&image_data, [SPLASH_W as u32, SPLASH_H as u32])?;
            let bmp = image_data.as_bitmap()?;
            self.gif_images.borrow_mut().push(bmp);
        }
        Ok(())
    }

    fn update_gif(&self) -> Result<(), nwg::NwgError> {
        let images = self.gif_images.borrow();
        if images.is_empty() {
            return Err(nwg::NwgError::ImageDecoderError(
                -1,
                "no gif images".to_string(),
            ));
        }
        let image_index = *self.gif_index.borrow() % images.len();
        self.gif_image.set_bitmap(Some(&images[image_index]));
        *self.gif_index.borrow_mut() = (image_index + 1) % images.len();
        Ok(())
    }

    fn start_timer(&self) {
        self.timer.start();
    }
}

mod basic_app_ui {
    use super::*;
    use native_windows_gui as nwg;
    use nwg::{Event, GridLayoutItem};
    use std::cell::RefCell;
    use std::ops::Deref;
    use std::rc::Rc;

    pub struct BasicAppUi {
        inner: Rc<BasicApp>,
        default_handler: RefCell<Vec<nwg::EventHandler>>,
    }

    impl nwg::NativeUi<BasicAppUi> for BasicApp {
        fn build_ui(mut data: BasicApp) -> Result<BasicAppUi, nwg::NwgError> {
            data.decoder = nwg::ImageDecoder::new()?;
            let border_width: i32 = 1;
            let window_size = (
                SPLASH_W + 2 * border_width,
                SPLASH_H + 2 * border_width,
            );

            // Controls
            nwg::Window::builder()
                .flags(nwg::WindowFlags::POPUP | nwg::WindowFlags::VISIBLE)
                .size(window_size)
                .center(true)
                .build(&mut data.window)?;

            nwg::ImageFrame::builder()
                .parent(&data.window)
                .size(window_size)
                .background_color(Some(BORDER_COLOR))
                .build(&mut data.border_image)?;

            nwg::ImageFrame::builder()
                .parent(&data.border_image)
                .size((SPLASH_W, SPLASH_H))
                .background_color(Some(BG_COLOR))
                .build(&mut data.gif_image)?;

            nwg::AnimationTimer::builder()
                .parent(&data.window)
                .interval(std::time::Duration::from_millis(GIF_DELAY))
                .build(&mut data.timer)?;

            // Wrap-up
            let ui = BasicAppUi {
                inner: Rc::new(data),
                default_handler: Default::default(),
            };

            // Layouts
            nwg::GridLayout::builder()
                .parent(&ui.window)
                .spacing(0)
                .margin([0, 0, 0, 0])
                .max_column(Some(1))
                .max_row(Some(1))
                .child_item(GridLayoutItem::new(&ui.border_image, 0, 0, 1, 1))
                .build(&ui.border_layout)?;

            nwg::GridLayout::builder()
                .parent(&ui.border_image)
                .spacing(0)
                .margin([
                    border_width as _,
                    border_width as _,
                    border_width as _,
                    border_width as _,
                ])
                .max_column(Some(1))
                .max_row(Some(1))
                .child_item(GridLayoutItem::new(&ui.gif_image, 0, 0, 1, 1))
                .build(&ui.bg_layout)?;

            // Events
            let evt_ui = Rc::downgrade(&ui.inner);
            let handle_events = move |evt, _evt_data, _handle| {
                if let Some(evt_ui) = evt_ui.upgrade().as_mut() {
                    match evt {
                        Event::OnWindowClose => {
                            evt_ui.exit();
                        }
                        Event::OnTimerTick => {
                            if let Err(e) = evt_ui.update_gif() {
                                eprintln!("{:?}", e);
                            }
                        }
                        _ => {}
                    }
                }
            };

            ui.default_handler
                .borrow_mut()
                .push(nwg::full_bind_event_handler(
                    &ui.window.handle,
                    handle_events,
                ));

            return Ok(ui);
        }
    }

    impl Drop for BasicAppUi {
        fn drop(&mut self) {
            let mut handlers = self.default_handler.borrow_mut();
            for handler in handlers.drain(0..) {
                nwg::unbind_event_handler(&handler);
            }
        }
    }

    impl Deref for BasicAppUi {
        type Target = BasicApp;

        fn deref(&self) -> &BasicApp {
            &self.inner
        }
    }
}

fn ui() -> Result<(), nwg::NwgError> {
    nwg::init()?;
    let app = BasicApp::build_ui(Default::default())?;
    app.load_gif()?;
    let _ = app.update_gif();
    app.start_timer();
    nwg::dispatch_thread_events();
    Ok(())
}

pub fn setup() {
    std::thread::spawn(move || {
        if let Err(e) = ui() {
            eprintln!("{:?}", e);
        }
    });
}