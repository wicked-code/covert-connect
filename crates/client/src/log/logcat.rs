use android_log_sys::{LogPriority, __android_log_write};
use std::{ffi::CString, io};
use tracing::{Level, Metadata};
use tracing_subscriber::fmt::MakeWriter;

const TAG: &[u8] = b"CovertConnect\0";

/// `tracing` writer that sends each formatted event to logcat.
pub struct MakeLogcatWriter;

pub struct LogcatWriter {
    priority: i32,
    buf: Vec<u8>,
}

impl<'a> MakeWriter<'a> for MakeLogcatWriter {
    type Writer = LogcatWriter;

    fn make_writer(&'a self) -> Self::Writer {
        LogcatWriter::new(LogPriority::INFO as i32)
    }

    fn make_writer_for(&'a self, meta: &Metadata<'_>) -> Self::Writer {
        let priority = match *meta.level() {
            Level::ERROR => LogPriority::ERROR,
            Level::WARN => LogPriority::WARN,
            Level::INFO => LogPriority::INFO,
            Level::DEBUG => LogPriority::DEBUG,
            Level::TRACE => LogPriority::VERBOSE,
        };
        LogcatWriter::new(priority as i32)
    }
}

impl LogcatWriter {
    fn new(priority: i32) -> Self {
        Self {
            priority,
            buf: Vec::new(),
        }
    }
}

impl io::Write for LogcatWriter {
    fn write(&mut self, data: &[u8]) -> io::Result<usize> {
        self.buf.extend_from_slice(data);
        Ok(data.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

// the fmt layer writes a whole event and then drops the writer
impl Drop for LogcatWriter {
    fn drop(&mut self) {
        while self.buf.last() == Some(&b'\n') {
            self.buf.pop();
        }
        self.buf.retain(|b| *b != 0);
        if let Ok(msg) = CString::new(std::mem::take(&mut self.buf)) {
            unsafe {
                __android_log_write(self.priority, TAG.as_ptr().cast(), msg.as_ptr());
            }
        }
    }
}
