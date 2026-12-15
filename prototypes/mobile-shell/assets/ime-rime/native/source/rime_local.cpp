// SPDX-License-Identifier: GPL-3.0-only
// Application-local librime bridge. Derived from the frozen research bridge;
// no editor text, network, OS IME registration, system dictionaries or Lua.
#include "rime_buffers.hpp"
#define XK_BackSpace 0xff08
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <dlfcn.h>
#include <filesystem>
#include <mutex>
#include <thread>
#include <unistd.h>

using namespace godot;
namespace buffers = plyra_rime;
static void native_anchor() {}
#ifndef PLYRA_BRIDGE_SOURCE_SHA
#define PLYRA_BRIDGE_SOURCE_SHA "unbuilt"
#endif
static std::thread::id engine_thread;
static std::mutex runtime_mutex;
static void* runtime_owner = nullptr;
static int64_t generation_mark = 0;
static constexpr int64_t MAX_COUNTER = 1073741823;

static Dictionary fail(const char* reason) {
  Dictionary result; result[String("accepted")] = false; result[String("reason")] = String(reason);
  result.make_read_only(); return result;
}
static Dictionary accepted() {
  Dictionary result; result[String("accepted")] = true; result.make_read_only(); return result;
}
static bool fixed(const Variant& raw, std::initializer_list<const char*> expected, Dictionary& out) {
  if (raw.get_type() != Variant::DICTIONARY) return false;
  out = raw; if (out.size() != static_cast<int64_t>(expected.size())) return false;
  Array keys = out.keys();
  for (int64_t i = 0; i < keys.size(); ++i) {
    if (keys[i].get_type() != Variant::STRING) return false;
    String key = keys[i]; if (key.length() > 32) return false;
    bool found = false; for (const char* name : expected) found = found || key == String(name);
    if (!found) return false;
  }
  return true;
}
static bool counter(const Variant& raw, int64_t& value) {
  if (raw.get_type() != Variant::INT) return false;
  value = static_cast<int64_t>(raw); return value >= 0 && value <= MAX_COUNTER;
}
static bool text(const Variant& raw, std::string& value, int64_t scalars, size_t bytes, bool empty = true) {
  if (raw.get_type() != Variant::STRING) return false;
  String input = raw; if (input.length() > scalars) return false;
  CharString utf = input.utf8(); value.assign(utf.get_data(), utf.length());
  return buffers::utf8(value, scalars, bytes, empty);
}
static String gd_string(const std::string& value) { return String::utf8(value.data(), value.size()); }

class PlyraLocalRime : public RefCounted {
  GDCLASS(PlyraLocalRime, RefCounted)
  void* library = nullptr;
  RimeApi* api = nullptr;
  RimeSessionId session = 0;
  int64_t generation = 0, epoch = -1, last_request = 0;
  bool foreground = true, active = false, prebuilt_runtime = false;
  std::string shared, user, staging, prebuilt, logs, composition;
  std::vector<std::string> candidate_ids;

  bool thread_ok() const { return std::this_thread::get_id() == engine_thread; }
  bool owned() const { return runtime_owner == this && api && library; }
  bool rotate() {
    if (generation_mark >= MAX_COUNTER) return false;
    generation = ++generation_mark; return true;
  }
  void retire() {
    auto previous = session; session = 0; epoch = -1; active = false;
    composition.clear(); candidate_ids.clear(); last_request = 0;
    if (previous && api) { api->clear_composition(previous); api->destroy_session(previous); }
  }
  void close_runtime() {
    retire();
    if (api) api->finalize();
    api = nullptr; if (library) dlclose(library); library = nullptr;
    // Release only after clear/destroy/finalize/dlclose fully return.
    if (runtime_owner == this) runtime_owner = nullptr;
    prebuilt_runtime = false;
  }
  Dictionary observe(bool handled, int64_t request) {
    auto commit = buffers::take_commit(api, session);
    auto current = buffers::snapshot(api, session);
    if (!commit.valid || !current.valid) { retire(); return fail("invalid_engine_buffer"); }
    size_t total = current.raw.size() + current.preedit.size() + commit.text.size();
    Array candidates; std::vector<std::string> next_ids;
    for (size_t i = 0; i < current.labels.size(); ++i) {
      std::string id = "g" + std::to_string(generation) + "r" + std::to_string(request)
        + "p" + std::to_string(current.page) + "i" + std::to_string(i);
      if (!buffers::utf8(id, 32, 128, false)) { retire(); return fail("candidate_id_budget"); }
      total += id.size() + current.labels[i].size();
      Dictionary item; item[String("id")] = gd_string(id); item[String("label")] = gd_string(current.labels[i]);
      item.make_read_only(); candidates.push_back(item); next_ids.push_back(id);
    }
    if (total > 4096) { retire(); return fail("engine_result_budget"); }
    candidates.make_read_only();
    Dictionary observation; observation[String("handled")] = handled;
    observation[String("composition")] = gd_string(current.raw);
    observation[String("preedit")] = gd_string(current.preedit);
    observation[String("candidates")] = candidates;
    observation[String("commit")] = commit.present ? Variant(gd_string(commit.text)) : Variant();
    observation.make_read_only();
    composition = current.raw; candidate_ids = std::move(next_ids);
    Dictionary result; result[String("accepted")] = true; result[String("observation")] = observation;
    result.make_read_only(); return result;
  }
protected:
  static void _bind_methods() {
    ClassDB::bind_method(D_METHOD("initialize", "profile_root"), &PlyraLocalRime::initialize);
    ClassDB::bind_method(D_METHOD("initialize_prebuilt", "profile_root", "cache_root"), &PlyraLocalRime::initialize_prebuilt);
    ClassDB::bind_method(D_METHOD("begin_field", "epoch", "sensitive"), &PlyraLocalRime::begin_field, DEFVAL(false));
    ClassDB::bind_method(D_METHOD("perform", "packet"), &PlyraLocalRime::perform);
    ClassDB::bind_method(D_METHOD("end_field"), &PlyraLocalRime::end_field);
    ClassDB::bind_method(D_METHOD("set_foreground", "foreground"), &PlyraLocalRime::set_foreground);
    ClassDB::bind_method(D_METHOD("shutdown"), &PlyraLocalRime::shutdown);
    ClassDB::bind_method(D_METHOD("status"), &PlyraLocalRime::status);
  }
public:
  ~PlyraLocalRime() {
    // The application coordinator explicitly shuts down on the owning thread.
    // Off-thread disposal cannot invoke Rime; the global slot stays failclosed.
    if (thread_ok() && runtime_owner == this) { std::lock_guard<std::mutex> lock(runtime_mutex); close_runtime(); }
  }
  Dictionary initialize(Variant raw_root) {
    return initialize_runtime(raw_root, Variant(), false);
  }
  Dictionary initialize_prebuilt(Variant raw_root, Variant raw_cache) {
    return initialize_runtime(raw_root, raw_cache, true);
  }
  Dictionary initialize_runtime(Variant raw_root, Variant raw_cache, bool use_prebuilt) {
    if (!thread_ok()) return fail("wrong_thread");
    std::lock_guard<std::mutex> lock(runtime_mutex);
    if (runtime_owner) return fail("runtime_busy");
    std::string supplied;
    if (!text(raw_root, supplied, 4096, 16384, false)) return fail("profile_type");
    namespace fs = std::filesystem;
    fs::path root(supplied);
    std::string name = root.filename().string();
    bool valid_name = name.size() == 39 && name.rfind("deploy-", 0) == 0;
    for (size_t i = 7; valid_name && i < name.size(); ++i)
      valid_name = (name[i] >= '0' && name[i] <= '9') || (name[i] >= 'a' && name[i] <= 'f');
    fs::path allowed = fs::path(OS::get_singleton()->get_user_data_dir().utf8().get_data()) / "ime-rime";
    std::error_code error;
    auto safe = [&error](const fs::path& path) {
      if (!path.is_absolute()) return false;
      fs::path cursor;
      for (const auto& part : path) {
        cursor /= part;
        auto info = fs::symlink_status(cursor, error);
        if (error || fs::is_symlink(info)) return false;
      }
      return true;
    };
    if (!valid_name || root.parent_path() != allowed || !safe(root) || !fs::is_directory(root, error))
      return fail("profile_identity");
    shared = (root / "shared").string();
    if (use_prebuilt && (!safe(shared) || !fs::is_directory(shared, error) || error))
      return fail("profile_shared");
    user = (root / "user").string(); staging = (root / "staging").string();
    prebuilt = (root / "prebuilt").string(); logs = (root / "logs").string();
    for (const auto& path : {user, staging, prebuilt, logs}) {
      if (!fs::create_directory(path, error) || error) return fail("profile_not_fresh");
      fs::permissions(path, fs::perms::owner_all, fs::perm_options::replace, error);
      if (error) return fail("profile_permissions");
    }
    if (!use_prebuilt) for (const char* item : {"default.yaml", "plyra_pinyin.schema.yaml", "plyra_pinyin.dict.yaml",
        "melt_eng.schema.yaml", "melt_eng.dict.yaml", "cn_dicts/8105.dict.yaml", "cn_dicts/base.dict.yaml",
        "en_dicts/en.dict.yaml", "en_dicts/en_ext.dict.yaml"}) {
      auto path = fs::path(shared) / item;
      if (!safe(path) || !fs::is_regular_file(path, error) || error) return fail("dictionary_missing");
    }
    Dl_info self{};
    if (!dladdr(reinterpret_cast<void*>(&native_anchor), &self) || !self.dli_fname) return fail("extension_location");
    fs::path rime_library = fs::path(self.dli_fname).parent_path() / "librime.1.17.0.dylib";
    if (!safe(rime_library) || !fs::is_regular_file(rime_library, error)) return fail("library_location");
    if (use_prebuilt) {
      std::string supplied_cache;
      if (!text(raw_cache, supplied_cache, 4096, 16384, false)) return fail("prebuilt_type");
      fs::path cache(supplied_cache);
      std::string identity = cache.filename().string();
      bool valid = identity.size() == 64;
      for (char c : identity) valid = valid && ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'));
      fs::path cache_parent = fs::path(self.dli_fname).parent_path().parent_path() / "ime-prebuilt";
      if (!valid || cache.parent_path() != cache_parent || !safe(cache) || !fs::is_directory(cache, error))
        return fail("prebuilt_identity");
      constexpr auto write_bits = fs::perms::owner_write | fs::perms::group_write | fs::perms::others_write;
      if ((fs::status(cache, error).permissions() & write_bits) != fs::perms::none || error)
        return fail("prebuilt_writable");
      const std::vector<std::string> expected = {"default.yaml", "melt_eng.schema.yaml", "melt_eng.table.bin",
          "melt_eng.prism.bin", "melt_eng.reverse.bin", "plyra_pinyin.schema.yaml", "plyra_pinyin.table.bin",
          "plyra_pinyin.prism.bin", "plyra_pinyin.reverse.bin"};
      uintmax_t total = 0;
      size_t count = 0;
      for (fs::directory_iterator it(cache, error), end; it != end && !error; it.increment(error)) {
        const auto path = it->path();
        const auto filename = path.filename().string();
        bool known = false; for (const auto& candidate : expected) known = known || filename == candidate;
        if (!known || !safe(path) || !fs::is_regular_file(path, error)) return fail("prebuilt_files");
        auto size = fs::file_size(path, error); total += size; ++count;
        if (error || !size || size > 20 * 1024 * 1024 || total > 32 * 1024 * 1024
            || (fs::status(path, error).permissions() & write_bits) != fs::perms::none || error)
          return fail("prebuilt_budget");
      }
      if (error || count != expected.size()) return fail("prebuilt_files");
      prebuilt = cache.string();
    }
    if (!rotate()) return fail("counter_exhausted");
    runtime_owner = this;
    library = dlopen(rime_library.c_str(), RTLD_NOW | RTLD_LOCAL);
    if (!library) { runtime_owner = nullptr; return fail("library_load"); }
    auto entry = reinterpret_cast<RimeApi*(*)()>(dlsym(library, "rime_get_api")); api = entry ? entry() : nullptr;
    bool available = api != nullptr;
#define REQUIRE(member) available = available && RIME_API_AVAILABLE(api, member)
    REQUIRE(setup); REQUIRE(initialize); REQUIRE(finalize); REQUIRE(deployer_initialize);
    REQUIRE(deploy_config_file); REQUIRE(deploy_schema); REQUIRE(create_session); REQUIRE(destroy_session);
    REQUIRE(select_schema); REQUIRE(process_key); REQUIRE(get_input); REQUIRE(get_context); REQUIRE(free_context);
    REQUIRE(get_commit); REQUIRE(free_commit); REQUIRE(clear_composition); REQUIRE(commit_composition);
    REQUIRE(select_candidate_on_current_page); REQUIRE(get_version);
#undef REQUIRE
    if (!available) { api = nullptr; dlclose(library); library = nullptr; runtime_owner = nullptr; return fail("library_abi"); }
    const char* modules[] = {"default", "deployer", nullptr};
    RIME_STRUCT(RimeTraits, traits);
    traits.shared_data_dir = shared.c_str(); traits.user_data_dir = user.c_str();
    traits.staging_dir = staging.c_str(); traits.prebuilt_data_dir = prebuilt.c_str(); traits.log_dir = logs.c_str();
    traits.modules = modules; traits.min_log_level = 3; traits.app_name = "rime.plyra_mobile";
    traits.distribution_name = "Plyra application-local Pinyin"; traits.distribution_code_name = "plyra_mobile";
    traits.distribution_version = "1";
    api->setup(&traits);
    if (std::string(api->get_version()) != "1.17.0") { close_runtime(); return fail("library_version"); }
    // A verified release cache is consumed read-only. In particular, never
    // fall back to dictionary deployment inside an input/focus callback.
    bool deployed = true;
    if (!use_prebuilt) {
      api->deployer_initialize(&traits);
      deployed = api->deploy_config_file("default.yaml", "config_version")
        && api->deploy_schema((fs::path(shared) / "melt_eng.schema.yaml").c_str())
        && api->deploy_schema((fs::path(shared) / "plyra_pinyin.schema.yaml").c_str());
    }
    api->initialize(&traits);
    if (!deployed) { close_runtime(); return fail("dictionary_deploy"); }
    prebuilt_runtime = use_prebuilt;
    buffers::contexts = buffers::contexts_freed = buffers::commits = buffers::commits_freed = 0;
    return accepted();
  }
  Dictionary begin_field(Variant field_epoch, Variant sensitive) {
    if (!thread_ok()) return fail("wrong_thread");
    int64_t next_epoch = 0;
    if (!counter(field_epoch, next_epoch) || sensitive.get_type() != Variant::BOOL) return fail("field_type");
    if (!owned() || !foreground) return fail("unavailable");
    retire(); if (!rotate()) return fail("counter_exhausted");
    if (static_cast<bool>(sensitive)) return fail("sensitive");
    session = api->create_session();
    if (!session || !api->select_schema(session, "plyra_pinyin")) { retire(); return fail("field_create"); }
    epoch = next_epoch; active = true;
    auto initial = buffers::snapshot(api, session);
    if (!initial.valid || !initial.raw.empty() || !initial.labels.empty()) { retire(); return fail("field_not_empty"); }
    Dictionary result; result[String("accepted")] = true; result[String("generation")] = generation;
    result[String("field_epoch")] = epoch; result.make_read_only(); return result;
  }
  Dictionary perform(Variant raw) {
    if (!thread_ok()) return fail("wrong_thread");
    if (!owned() || !foreground || !active || !session) return fail("unavailable");
    Dictionary packet;
    if (!fixed(raw, {"schema", "field_epoch", "generation", "request", "composition", "action"}, packet)) return fail("packet_shape");
    int64_t schema = 0, incoming_epoch = 0, incoming_generation = 0, request = 0;
    if (!counter(packet[String("schema")], schema) || schema != 2
      || !counter(packet[String("field_epoch")], incoming_epoch) || !counter(packet[String("generation")], incoming_generation)
      || !counter(packet[String("request")], request)) return fail("packet_counter");
    if (incoming_epoch != epoch || incoming_generation != generation || request <= last_request) return fail("stale_packet");
    std::string before;
    if (!text(packet[String("composition")], before, 256, 1024)) return fail("packet_text");
    Variant raw_action = packet[String("action")];
    if (raw_action.get_type() != Variant::DICTIONARY) return fail("action_type");
    Dictionary action = raw_action;
    Variant raw_kind = action.get(String("kind"), Variant()); std::string kind;
    if (!text(raw_kind, kind, 32, 128, false)) return fail("action_kind");
    Dictionary verified; std::string value;
    if (kind == "character") {
      if (!fixed(action, {"kind", "text"}, verified) || !text(action[String("text")], value, 1, 4, false)) return fail("character_type");
    } else if (kind == "choose_candidate") {
      if (!fixed(action, {"kind", "id"}, verified) || !text(action[String("id")], value, 32, 128, false)) return fail("candidate_type");
    } else if (kind == "backspace" || kind == "confirm" || kind == "cancel") {
      if (!fixed(action, {"kind"}, verified)) return fail("action_shape");
    } else return fail("action_kind");
    if (before != (kind == "cancel" ? "" : composition)) return fail("composition_mismatch");
    int selected = -1;
    if (kind == "choose_candidate") {
      for (size_t i = 0; i < candidate_ids.size(); ++i) if (candidate_ids[i] == value) selected = static_cast<int>(i);
      if (selected < 0) return fail("stale_candidate");
    }
    last_request = request; bool handled = false;
    if (kind == "character") {
      // Full Pinyin/common English schema accepts ASCII keysyms. Unsupported
      // Unicode is explicitly unhandled; no algorithm/native fallback here.
      if (value.size() == 1) handled = api->process_key(session, static_cast<unsigned char>(value[0]), 0);
    } else if (kind == "backspace") handled = api->process_key(session, XK_BackSpace, 0);
    else if (kind == "confirm") handled = api->commit_composition(session);
    else if (kind == "choose_candidate") handled = api->select_candidate_on_current_page(session, selected);
    else { api->clear_composition(session); handled = true; }
    return observe(handled, request);
  }
  Dictionary end_field() {
    if (!thread_ok()) return fail("wrong_thread");
    if (!owned()) return fail("unavailable");
    retire(); if (!rotate()) return fail("counter_exhausted"); return accepted();
  }
  Dictionary set_foreground(Variant value) {
    if (!thread_ok()) return fail("wrong_thread");
    if (value.get_type() != Variant::BOOL) return fail("foreground_type");
    bool next = static_cast<bool>(value); if (next == foreground) return accepted();
    foreground = next;
    if (!next && owned()) { retire(); if (!rotate()) return fail("counter_exhausted"); }
    return accepted();
  }
  Dictionary shutdown() {
    if (!thread_ok()) return fail("wrong_thread");
    std::lock_guard<std::mutex> lock(runtime_mutex);
    if (runtime_owner != this) return accepted();
    close_runtime(); return accepted();
  }
  Dictionary status() {
    if (!thread_ok()) return fail("wrong_thread");
    Dictionary result;
    result[String("accepted")] = true; result[String("owned")] = owned();
    result[String("bridge_source_sha256")] = String(PLYRA_BRIDGE_SOURCE_SHA);
    result[String("engine_version")] = String("1.17.0");
    result[String("active")] = active; result[String("foreground")] = foreground;
    result[String("prebuilt")] = prebuilt_runtime;
    result[String("generation")] = generation; result[String("field_epoch")] = epoch;
    result[String("last_request")] = last_request;
    result[String("contexts")] = buffers::contexts; result[String("contexts_freed")] = buffers::contexts_freed;
    result[String("commits")] = buffers::commits; result[String("commits_freed")] = buffers::commits_freed;
    result.make_read_only(); return result;
  }
};
static void initialize_module(ModuleInitializationLevel level) {
  if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
  engine_thread = std::this_thread::get_id(); GDREGISTER_CLASS(PlyraLocalRime);
}
static void terminate_module(ModuleInitializationLevel) {}
extern "C" GDExtensionBool GDE_EXPORT plyra_local_rime_init(GDExtensionInterfaceGetProcAddress get_proc,
  GDExtensionClassLibraryPtr library, GDExtensionInitialization* initialization) {
  GDExtensionBinding::InitObject object(get_proc, library, initialization);
  object.register_initializer(initialize_module); object.register_terminator(terminate_module);
  object.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE); return object.init();
}
