#import "GeneratedPluginRegistrant.h"

// cbindgen emits Option<IosFrame> as an opaque struct and Rust char as uint32_t.
// Hide only that generated prototype; Swift uses the callback ABI below.
#define ios_preview_set rustdesk_unused_generated_preview
#import "bridge_generated.h"
#undef ios_preview_set

#include <stdint.h>
#include <stddef.h>
typedef void (*RustDeskPreviewFrame)(uint64_t, const uint8_t *, size_t, size_t, size_t);
void ios_preview_set(const char *, uint64_t, RustDeskPreviewFrame);
void ios_set_cellular_path(uint8_t active);
