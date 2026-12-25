#import "GeneratedPluginRegistrant.h"

#import "bridge_generated.h"

#include <stdint.h>
#include <stddef.h>
typedef void (*RustDeskPreviewFrame)(uint64_t, const uint8_t *, size_t, size_t, size_t);
void ios_preview_set(const char *, uint64_t, RustDeskPreviewFrame);
