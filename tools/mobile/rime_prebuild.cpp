// SPDX-License-Identifier: GPL-3.0-only
// Offline build helper only. Never loaded by the desktop or an editor field.
#include <rime_api.h>
#include <dlfcn.h>
#include <filesystem>
#include <iostream>
#include <string>
int main(int argc, char** argv) {
  if (argc != 3) return 2;
  const std::string root = argv[2], shared = root + "/shared", user = root + "/user",
      staging = root + "/staging", prebuilt = root + "/prebuilt", logs = root + "/logs";
  for (const auto& path : {user, staging, prebuilt, logs})
    if (!std::filesystem::create_directory(path)) return 3;
  void* library = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!library) return 4;
  auto getter = reinterpret_cast<RimeApi*(*)()>(dlsym(library, "rime_get_api"));
  RimeApi* api = getter ? getter() : nullptr;
  if (!api || !RIME_API_AVAILABLE(api, deploy_schema)
      || !api->get_version() || std::string(api->get_version()) != "1.17.0") return 5;
  const char* modules[] = {"default", "deployer", nullptr};
  RIME_STRUCT(RimeTraits, traits);
  traits.shared_data_dir = shared.c_str(); traits.user_data_dir = user.c_str();
  traits.staging_dir = staging.c_str(); traits.prebuilt_data_dir = prebuilt.c_str();
  traits.log_dir = logs.c_str(); traits.modules = modules; traits.min_log_level = 3;
  traits.app_name = "rime.plyra_offline_prebuild";
  traits.distribution_name = "Plyra application-local Pinyin";
  traits.distribution_code_name = "plyra_mobile"; traits.distribution_version = "1";
  api->setup(&traits); api->deployer_initialize(&traits);
  const bool built = api->deploy_config_file("default.yaml", "config_version")
      && api->deploy_schema((shared + "/melt_eng.schema.yaml").c_str())
      && api->deploy_schema((shared + "/plyra_pinyin.schema.yaml").c_str());
  api->initialize(&traits);
  auto session = api->create_session();
  bool accepted = built && session && api->select_schema(session, "plyra_pinyin");
  for (char key : std::string("nihao")) accepted = api->process_key(session, key, 0) && accepted;
  accepted = api->commit_composition(session) && accepted;
  RIME_STRUCT(RimeCommit, commit);
  const bool committed = api->get_commit(session, &commit);
  accepted = accepted && committed && commit.text && std::string(commit.text) == "你好";
  if (committed) api->free_commit(&commit);
  if (session) api->destroy_session(session);
  api->finalize(); dlclose(library);
  std::cout << "{\"accepted\":" << (accepted ? "true" : "false") << ",\"version\":\"1.17.0\",\"canary\":\"nihao -> 你好\"}\n";
  return accepted ? 0 : 1;
}
