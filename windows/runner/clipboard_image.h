#ifndef RUNNER_CLIPBOARD_IMAGE_H_
#define RUNNER_CLIPBOARD_IMAGE_H_

#include <windows.h>

#include <optional>
#include <string>

// Reads an image from the Windows clipboard (file drop, PNG format, or DIB
// bitmap) and returns a UTF-8 path to a local PNG/JPG/WebP file ready to send.
std::optional<std::string> ReadClipboardImageToTempFile(HWND owner);

#endif  // RUNNER_CLIPBOARD_IMAGE_H_
