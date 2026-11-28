.text

.globl _remember_all_chats
_remember_all_chats:
    // The original frame has free slots at sp+0, sp+8 and sp+0x18.
    add x24, x20, #0x20
    str x24, [sp]
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    mov x0, x20
    bl Lsidebar_indices
    ldp x29, x30, [sp], #16
    str w0, [sp, #8]
    str w2, [sp, #0x18]
    ret

.globl _sidebar_folder_row
_sidebar_folder_row:
    ldr x24, [sp]
    ldr w9, [sp, #8]
    ldr w10, [sp, #0x18]
    sub x11, x21, #1
    cmp x11, x10
    b.eq Luse_all_chats_index
    // Convert the display index to its custom-folder rank, then to the raw index.
    cset x13, hi
    sub x11, x11, x13
    cmp x11, x9
    cinc x11, x11, hs
    b Lread_row
Luse_all_chats_index:
    mov x11, x9
Lread_row:
    mov x13, #0x68
    madd x24, x11, x13, x24
    ldp q1, q0, [x24, #0x20]
    ret

// x0 = array. Returns x0 = raw All Chats index, x1 = count, x2 = displayed index.
// A missing All Chats has index count in both orders.
Lsidebar_indices:
    add x8, x0, #0x20
    ldr x1, [x0, #0x10]
    mov x0, #0
    mov w9, #0x68
    cbz x1, Lno_all_chats
Lfind_all_chats:
    // The AppKit build's sidebarId getter uses this same nil payload test.
    ldr x10, [x8, #0x10]
    cbz x10, Lfound_all_chats
    add x8, x8, x9
    add x0, x0, #1
    cmp x0, x1
    b.lo Lfind_all_chats
Lno_all_chats:
    mov x2, x1
    ret
Lfound_all_chats:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    mov x0, #-1
    bl Lposition_preference
    mov x2, x0
    ldp x0, x1, [sp, #16]
    ldp x29, x30, [sp], #32
    cmp x2, #1
    b.lt Luse_synced_index
    cmp x2, x1
    csel x2, x2, x1, lo
    sub x2, x2, #1
    ret
Luse_synced_index:
    mov x2, x0
    ret

.globl _sidebar_drop
_sidebar_drop:
    // The Swift closure context captures the source and target table rows.
    ldp x1, x2, [x20, #0x10]
#ifdef SIDEBAR_TEST
.globl _test_sidebar_drop
_test_sidebar_drop:
#endif
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x19, x20, [sp, #16]
    stp x21, x22, [sp, #32]
    stp x23, x24, [sp, #48]
    mov x19, x0
    sub x20, x1, #1
    sub x21, x2, #1
    bl Lsidebar_indices
    mov x22, x0
    mov x23, x2
    cmp x20, x1
    b.hs Ldrop_no_sync
    cmp x21, x1
    b.hs Ldrop_no_sync
    cmp x20, x21
    b.eq Ldrop_no_sync
    cmp x22, x1
    b.eq Lmove_raw

    cmp x20, x23
    b.eq Ldrop_all_chats
    // A custom folder crossing All Chats shifts All Chats by one displayed row.
    cset x8, hi
    sub x20, x20, x8
    b Lcustom_destination

Ldrop_all_chats:
    add x0, x21, #1
    bl Lposition_preference
    b Ldrop_no_sync

Lcustom_destination:
    // x8 is set if the source was below All Chats. Use inclusive destination
    // tests so dropping directly onto the All Chats row also moves it.
    cmp x8, #0
    b.ne Lcustom_from_below
    cmp x21, x23
    b.lo Ltranslate_custom_indices
    sub x23, x23, #1
    b Lcustom_crossing
Lcustom_from_below:
    cmp x21, x23
    b.hi Ltranslate_custom_indices
    add x23, x23, #1
Lcustom_crossing:
    add x0, x23, #1
    bl Lposition_preference
Ltranslate_custom_indices:
    cmp x21, x23
    cset x8, hi
    sub x21, x21, x8
    cmp x20, x21
    b.eq Ldrop_no_sync
    cmp x20, x22
    cinc x20, x20, hs
    cmp x21, x22
    cinc x21, x21, hs

    // Moving a custom folder across the synced All Chats position shifts it.
    // Restore that position before returning the array to Telegram's sync code.
    mov x23, x22
    cmp x20, x22
    b.hi Lraw_from_below
    cmp x21, x22
    cset x8, hi
    sub x23, x23, x8
    b Lmove_and_restore
Lraw_from_below:
    cmp x21, x22
    cinc x23, x23, lo
Lmove_and_restore:
    bl Lmove_raw_indices
    cmp x23, x22
    b.eq Ldrop_return
    mov x24, x0
    mov x1, x23
    mov x2, x22
    mov x3, #0
    mov x4, #0
    bl Lmove_filters
    mov x19, x0
    mov x0, x24
    bl Lrelease_array
    mov x0, x19
    b Ldrop_return
Lmove_raw:
    bl Lmove_raw_indices
    b Ldrop_return
Ldrop_no_sync:
    mov x0, x19
    bl Lretain_array
    mov x0, x19
Ldrop_return:
    ldp x23, x24, [sp, #48]
    ldp x21, x22, [sp, #32]
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #64
    ret

Lmove_raw_indices:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, #0
    mov x4, #0
    b Lmove_filters

#ifdef SIDEBAR_TEST
Lposition_preference:
    b _test_position_preference
Lmove_filters:
    b _test_move_filters
Lretain_array:
    b _test_retain_array
Lrelease_array:
    b _test_release_array
#else

.macro load_ref reg, name
    adr \reg, \name
    ldrsw x16, [\reg]
    ldr \reg, [\reg, x16]
.endm

// Pass -1 to read, or a positive one-based slot to save a local preference.
Lposition_preference:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    stp x19, x20, [sp, #16]
    mov x19, x0
    load_ref x0, _ref_defaults_class
    load_ref x1, _ref_standard_defaults
    bl Lsend_message
    mov x20, x0

    load_ref x0, _ref_string_class
    load_ref x1, _ref_make_string
    adr x2, Lposition_key
    bl Lsend_message
    mov x2, x0
    mov x0, x20
    cmp x19, #0
    b.ge Lwrite_position
    load_ref x1, _ref_read_integer
    bl Lsend_message
    b Ldone_preference
Lwrite_position:
    mov x3, x2
    mov x2, x19
    load_ref x1, _ref_write_integer
    bl Lsend_message
    mov x0, x19
Ldone_preference:
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #32
    ret

Lposition_key:
    .asciz "TGLocalAllChatsSidebarPosition"
    .p2align 2

.globl _call_send_message, _call_move_filters, _call_retain_array, _call_release_array
Lsend_message:
_call_send_message:
    .long 0
Lmove_filters:
_call_move_filters:
    .long 0
Lretain_array:
_call_retain_array:
    .long 0
Lrelease_array:
_call_release_array:
    .long 0

.globl _ref_defaults_class, _ref_standard_defaults, _ref_string_class
.globl _ref_make_string, _ref_read_integer, _ref_write_integer
_ref_defaults_class:
    .long 0
_ref_standard_defaults:
    .long 0
_ref_string_class:
    .long 0
_ref_make_string:
    .long 0
_ref_read_integer:
    .long 0
_ref_write_integer:
    .long 0

.globl _use_bundle_icon
_use_bundle_icon:
    // Keep the original NSApplication and selector for the pending setter.
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    load_ref x0, _ref_bundle_class
    load_ref x1, _ref_main_bundle
    bl Lsend_message
    str x0, [sp, #-16]!

    load_ref x0, _ref_string_class
    load_ref x1, _ref_make_string
    adr x2, Licon_resource
    bl Lsend_message
    mov x2, x0
    ldr x0, [sp], #16
    load_ref x1, _ref_bundle_image
    bl Lsend_message
    cbz x0, Lfinish_icon
    mov x23, x0
Lfinish_icon:
    mov x2, x23
    ldp x0, x1, [sp, #16]
    ldp x29, x30, [sp], #32
    ret

Licon_resource:
    .asciz "AppIconOverride.icns"
    .p2align 2

.globl _ref_bundle_class, _ref_main_bundle, _ref_bundle_image
_ref_bundle_class:
    .long 0
_ref_main_bundle:
    .long 0
_ref_bundle_image:
    .long 0
#endif
