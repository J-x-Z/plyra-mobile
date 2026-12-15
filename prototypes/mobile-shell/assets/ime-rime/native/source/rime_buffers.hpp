// SPDX-License-Identifier: GPL-3.0-only
#pragma once
// Owned bounded copies of verified librime C API buffers; no Godot/editor.
#include "rime_api.h"
#include <cstring>
#include <string>
#include <vector>
namespace plyra_rime {
static int contexts=0, contexts_freed=0, commits=0, commits_freed=0;
static bool utf8(const std::string& text, size_t scalars, size_t bytes, bool empty = true) {
  if (text.size() > bytes || (!empty && text.empty())) return false;
  size_t count = 0;
  for (size_t pos = 0; pos < text.size();) {
    unsigned char lead = text[pos++]; unsigned int point = 0, minimum = 0; int remaining = 0;
    if (lead < 0x80) point = lead;
    else if (lead >= 0xc2 && lead <= 0xdf) { point = lead & 31; minimum = 0x80; remaining = 1; }
    else if (lead >= 0xe0 && lead <= 0xef) { point = lead & 15; minimum = 0x800; remaining = 2; }
    else if (lead >= 0xf0 && lead <= 0xf4) { point = lead & 7; minimum = 0x10000; remaining = 3; }
    else return false;
    if (pos + remaining > text.size()) return false;
    for (int i = 0; i < remaining; ++i) {
      unsigned char byte = text[pos++]; if ((byte & 0xc0) != 0x80) return false;
      point = (point << 6) | (byte & 63);
    }
    if (point < minimum || point > 0x10ffff || (point >= 0xd800 && point <= 0xdfff) || point < 32 || point == 127) return false;
    if (++count > scalars) return false;
  }
  return true;
}
static bool copy_text(const char* data, std::string& output, size_t scalars, size_t bytes, bool empty = true) {
  if (!data) { output.clear(); return empty; }
  size_t length = strnlen(data, bytes + 1);
  if (length > bytes) return false;
  output.assign(data, length); return utf8(output, scalars, bytes, empty);
}
static bool boundary(const std::string& text, int offset) {
  return offset >= 0 && static_cast<size_t>(offset) <= text.size()
    && (static_cast<size_t>(offset) == text.size() || (static_cast<unsigned char>(text[offset]) & 0xc0) != 0x80);
}
struct Snapshot {
  bool obtained = false, valid = true;
  std::string raw, preedit;
  std::vector<std::string> labels;
  int length = 0, cursor = 0, selection_start = 0, selection_end = 0, page = 0;
};
static Snapshot snapshot(RimeApi* api, RimeSessionId session) {
  Snapshot out;
  // get_input is borrowed until an edit; copy the bounded bytes now.
  out.valid = copy_text(api->get_input(session), out.raw, 256, 1024);
  RIME_STRUCT(RimeContext, context);
  if (!api->get_context(session, &context)) { out.valid = false; return out; }
  ++contexts; out.obtained = true;
  out.valid = out.valid && copy_text(context.composition.preedit, out.preedit, 256, 1024);
  out.length = context.composition.length; out.cursor = context.composition.cursor_pos;
  out.selection_start = context.composition.sel_start; out.selection_end = context.composition.sel_end;
  out.page = context.menu.page_no;
  out.valid = out.valid && out.length >= 0 && out.length <= 1024
    && static_cast<size_t>(out.length) == out.preedit.size()
    && boundary(out.preedit, out.cursor) && boundary(out.preedit, out.selection_start)
    && boundary(out.preedit, out.selection_end) && out.selection_start <= out.selection_end
    && out.page >= 0 && out.page <= 1073741823
    && context.menu.num_candidates >= 0 && context.menu.num_candidates <= 16
    && (context.menu.num_candidates == 0 || context.menu.candidates != nullptr);
  if (out.valid) {
    for (int i = 0; i < context.menu.num_candidates; ++i) {
      std::string label;
      if (!copy_text(context.menu.candidates[i].text, label, 64, 256, false)) { out.valid = false; break; }
      out.labels.push_back(label);
    }
  }
  // All retained data is owned std::string/vector memory, not Rime pointers.
  if (api->free_context(&context)) ++contexts_freed;
  else out.valid = false;
  return out;
}
struct Commit { bool present = false, valid = true; std::string text; };
static Commit take_commit(RimeApi* api, RimeSessionId session) {
  Commit out; RIME_STRUCT(RimeCommit, commit);
  if (!api->get_commit(session, &commit)) return out;
  ++commits; out.present = true;
  out.valid = copy_text(commit.text, out.text, 256, 1024, false);
  if (api->free_commit(&commit)) ++commits_freed; else out.valid = false;
  return out;
}

}
