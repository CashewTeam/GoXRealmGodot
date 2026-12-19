#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include "gdextension_interface.h"

namespace gox {

// Godot 4.8 float_64 ABI opaque value storage sizes (verified from extension_api.json).
struct alignas(8) GdString {
    uint8_t opaque[8] = {};
};

struct alignas(8) GdStringName {
    uint8_t opaque[8] = {};
};

struct alignas(8) GdPackedByteArray {
    uint8_t opaque[16] = {};
};

struct alignas(8) GdVariant {
    uint8_t opaque[24] = {};
};

struct GdExtApi {
    GDExtensionInterfaceGetProcAddress get_proc = nullptr;
    GDExtensionClassLibraryPtr library = nullptr;

    // ClassDB & Object
    GDExtensionInterfaceClassdbRegisterExtensionClass4 classdb_register_extension_class4 = nullptr;
    GDExtensionInterfaceClassdbUnregisterExtensionClass classdb_unregister_extension_class = nullptr;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod classdb_register_extension_class_method = nullptr;
    GDExtensionInterfaceClassdbRegisterExtensionClassSignal classdb_register_extension_class_signal = nullptr;
    GDExtensionInterfaceClassdbConstructObject2 classdb_construct_object2 = nullptr;
    GDExtensionInterfaceClassdbGetMethodBind classdb_get_method_bind = nullptr;
    GDExtensionInterfaceObjectSetInstance object_set_instance = nullptr;
    GDExtensionInterfaceObjectSetInstanceBinding object_set_instance_binding = nullptr;
    GDExtensionInterfaceObjectMethodBindCall object_method_bind_call = nullptr;
    GDExtensionInterfaceObjectMethodBindPtrcall object_method_bind_ptrcall = nullptr;

    // Variant
    GDExtensionInterfaceVariantNewNil variant_new_nil = nullptr;
    GDExtensionInterfaceVariantNewCopy variant_new_copy = nullptr;
    GDExtensionInterfaceVariantDestroy variant_destroy = nullptr;
    GDExtensionInterfaceVariantGetType variant_get_type = nullptr;
    GDExtensionInterfaceGetVariantFromTypeConstructor get_variant_from_type_constructor = nullptr;
    GDExtensionInterfaceGetVariantToTypeConstructor get_variant_to_type_constructor = nullptr;
    GDExtensionInterfaceVariantGetPtrConstructor variant_get_ptr_constructor = nullptr;
    GDExtensionInterfaceVariantGetPtrDestructor variant_get_ptr_destructor = nullptr;
    GDExtensionInterfaceVariantGetPtrBuiltinMethod variant_get_ptr_builtin_method = nullptr;

    // Strings & PackedByteArray
    GDExtensionInterfaceStringNameNewWithUtf8Chars string_name_new_with_utf8_chars = nullptr;
    GDExtensionInterfaceStringNewWithUtf8CharsAndLen string_new_with_utf8_chars_and_len = nullptr;
    GDExtensionInterfaceStringToUtf8Chars string_to_utf8_chars = nullptr;
    GDExtensionInterfacePackedByteArrayOperatorIndex packed_byte_array_operator_index = nullptr;

    // RefCounted / Library / Logging
    GDExtensionInterfaceRefSetObject ref_set_object = nullptr;
    GDExtensionInterfaceRefGetObject ref_get_object = nullptr;
    GDExtensionInterfaceGetLibraryPath get_library_path = nullptr;
    GDExtensionInterfacePrintWarning print_warning = nullptr;
    GDExtensionInterfacePrintError print_error = nullptr;

    // Cached constructors/destructors/converters
    GDExtensionPtrDestructor string_dtor = nullptr;
    GDExtensionPtrDestructor string_name_dtor = nullptr;
    GDExtensionPtrConstructor pba_ctor = nullptr;
    GDExtensionPtrDestructor pba_dtor = nullptr;
    GDExtensionPtrBuiltInMethod pba_resize = nullptr;

    GDExtensionVariantFromTypeConstructorFunc variant_from_bool = nullptr;
    GDExtensionVariantFromTypeConstructorFunc variant_from_int = nullptr;
    GDExtensionVariantFromTypeConstructorFunc variant_from_float = nullptr;
    GDExtensionVariantFromTypeConstructorFunc variant_from_string = nullptr;
    GDExtensionVariantFromTypeConstructorFunc variant_from_string_name = nullptr;
    GDExtensionVariantFromTypeConstructorFunc variant_from_pba = nullptr;
    GDExtensionVariantFromTypeConstructorFunc variant_from_object = nullptr;

    GDExtensionTypeFromVariantConstructorFunc variant_to_bool = nullptr;
    GDExtensionTypeFromVariantConstructorFunc variant_to_int = nullptr;
    GDExtensionTypeFromVariantConstructorFunc variant_to_float = nullptr;
    GDExtensionTypeFromVariantConstructorFunc variant_to_string = nullptr;
    GDExtensionTypeFromVariantConstructorFunc variant_to_object = nullptr;

    // Cached Godot Engine MethodBinds (Godot 4.8 hashes)
    GDExtensionMethodBindPtr mb_image_create_from_data = nullptr;
    GDExtensionMethodBindPtr mb_image_set_data = nullptr;
    GDExtensionMethodBindPtr mb_image_texture_create_from_image = nullptr;
    GDExtensionMethodBindPtr mb_image_texture_set_image = nullptr;
    GDExtensionMethodBindPtr mb_image_texture_update = nullptr;
    GDExtensionMethodBindPtr mb_object_emit_signal = nullptr;

    bool init(GDExtensionInterfaceGetProcAddress p_get_proc, GDExtensionClassLibraryPtr p_library);
    bool init_scene_binds();
};

extern GdExtApi g_api;

// RAII helpers around Godot opaque types
class ScopedString {
public:
    ScopedString() {
        g_api.string_new_with_utf8_chars_and_len(&val_, "", 0);
    }
    explicit ScopedString(const std::string &s) {
        g_api.string_new_with_utf8_chars_and_len(&val_, s.data(), static_cast<GDExtensionInt>(s.size()));
    }
    explicit ScopedString(const char *s) {
        std::string tmp = s ? s : "";
        g_api.string_new_with_utf8_chars_and_len(&val_, tmp.data(), static_cast<GDExtensionInt>(tmp.size()));
    }
    ~ScopedString() {
        if (g_api.string_dtor) {
            g_api.string_dtor(&val_);
        }
    }
    ScopedString(const ScopedString &) = delete;
    ScopedString &operator=(const ScopedString &) = delete;

    GDExtensionStringPtr ptr() { return &val_; }
    GDExtensionConstStringPtr cptr() const { return &val_; }

private:
    GdString val_;
};

class ScopedStringName {
public:
    explicit ScopedStringName(const char *s) {
        g_api.string_name_new_with_utf8_chars(&val_, s ? s : "");
    }
    ~ScopedStringName() {
        if (g_api.string_name_dtor) {
            g_api.string_name_dtor(&val_);
        }
    }
    ScopedStringName(const ScopedStringName &) = delete;
    ScopedStringName &operator=(const ScopedStringName &) = delete;

    GDExtensionStringNamePtr ptr() { return &val_; }
    GDExtensionConstStringNamePtr cptr() const { return &val_; }

private:
    GdStringName val_;
};

class ScopedVariant {
public:
    ScopedVariant() { g_api.variant_new_nil(&val_); }
    ~ScopedVariant() {
        if (g_api.variant_destroy) {
            g_api.variant_destroy(&val_);
        }
    }
    ScopedVariant(const ScopedVariant &) = delete;
    ScopedVariant &operator=(const ScopedVariant &) = delete;

    void reset_nil() {
        g_api.variant_destroy(&val_);
        g_api.variant_new_nil(&val_);
    }

    void set_copy(GDExtensionConstVariantPtr src) {
        g_api.variant_destroy(&val_);
        g_api.variant_new_copy(&val_, src);
    }

    void set_bool(bool b) {
        g_api.variant_destroy(&val_);
        GDExtensionBool gb = b ? 1 : 0;
        g_api.variant_from_bool(&val_, &gb);
    }

    void set_int(int64_t v) {
        g_api.variant_destroy(&val_);
        g_api.variant_from_int(&val_, &v);
    }

    void set_float(double v) {
        g_api.variant_destroy(&val_);
        g_api.variant_from_float(&val_, &v);
    }

    void set_string(const std::string &s) {
        g_api.variant_destroy(&val_);
        ScopedString gs(s);
        g_api.variant_from_string(&val_, gs.ptr());
    }

    void set_string_name(const char *s) {
        g_api.variant_destroy(&val_);
        ScopedStringName sn(s);
        g_api.variant_from_string_name(&val_, sn.ptr());
    }

    void set_packed_byte_array(GdPackedByteArray *pba) {
        g_api.variant_destroy(&val_);
        g_api.variant_from_pba(&val_, pba);
    }

    GDExtensionObjectPtr as_object() const {
        if (g_api.variant_get_type(&val_) != GDEXTENSION_VARIANT_TYPE_OBJECT) {
            return nullptr;
        }
        GDExtensionObjectPtr obj = nullptr;
        g_api.variant_to_object(&obj, const_cast<GdVariant *>(&val_));
        return obj;
    }

    bool is_nil() const {
        return g_api.variant_get_type(&val_) == GDEXTENSION_VARIANT_TYPE_NIL;
    }

    GDExtensionVariantPtr ptr() { return &val_; }
    GDExtensionConstVariantPtr cptr() const { return &val_; }

private:
    GdVariant val_;
};

std::string gd_string_to_utf8(GDExtensionConstStringPtr p_str);
std::string gd_variant_to_utf8(GDExtensionConstVariantPtr p_var);
int64_t gd_variant_to_int(GDExtensionConstVariantPtr p_var);
double gd_variant_to_double(GDExtensionConstVariantPtr p_var);
bool gd_variant_to_bool(GDExtensionConstVariantPtr p_var);

void gd_log_warn(const std::string &msg, const char *func = "goxrealm_webview");
void gd_log_error(const std::string &msg, const char *func = "goxrealm_webview");

} // namespace gox
