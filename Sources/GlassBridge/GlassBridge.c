#include "GlassBridge.h"
// Call the dynamically resolved value method with Swift's indirect result and self registers.
typedef void __attribute__((swiftcall)) (*LTGlassModifier)(
    void * __attribute__((swift_indirect_result)), const void *,
    const void * __attribute__((swift_context)));
void LTApplyGlass(void *function, void *result, const void *options, const void *glass) {
    ((LTGlassModifier)function)(result, options, glass);
}
