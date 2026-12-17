// PortalRetro look for the native SDL2 apps of PortalOS (header only).
//
// PortalRetro is the home screen of PortalOS on the Trimui Brick and a second
// interface on the Smart Pro (portal.conf: boot_ui=brick). Apps call
// portal_retro::load() once: when PortalRetro is in use, the returned Look
// carries the colours of the PortalRetro theme picked in PortalOS
// (portal.conf: brick_theme, same table as src/ui/brick_theme.cpp of PortalOS)
// and the helpers draw its background, top stripe, cards and focus; otherwise
// the app's own classic colours are kept.
#pragma once

#include <SDL.h>

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <vector>

namespace portal_retro {

struct Look {
  bool retro = false;  // PortalRetro in use: the helpers draw its look
  bool pixel = false;  // Pixel 16: pixel font, hard shadows
  SDL_Color bg_top{}, bg_bottom{};
  float scanlines = 0.0f;
  SDL_Color accent[4]{};
  SDL_Color on_accent{};
  // Roles used by the apps (filled from the theme, or classic colours).
  SDL_Color bg{}, header{}, title{}, text{}, sub{}, dim{};
  SDL_Color panel{}, panel_border{}, select{}, card_hi{};
  SDL_Color tab_on{}, tab_on_text{}, tab_off{}, tab_off_text{};
  SDL_Color good{}, info{}, warn{}, bad{};
  SDL_Color track{}, fill{}, footer{}, footer_text{}, overlay{}, dialog{};
};

inline SDL_Color rgb(unsigned hex, Uint8 a = 255) {
  return SDL_Color{static_cast<Uint8>((hex >> 16) & 0xFF), static_cast<Uint8>((hex >> 8) & 0xFF),
                   static_cast<Uint8>(hex & 0xFF), a};
}

inline SDL_Color mix(SDL_Color a, SDL_Color b, float t) {
  auto m = [t](Uint8 x, Uint8 y) { return static_cast<Uint8>(x + (y - x) * t + 0.5f); };
  return SDL_Color{m(a.r, b.r), m(a.g, b.g), m(a.b, b.b), m(a.a, b.a)};
}

inline SDL_Color alpha(SDL_Color c, Uint8 a) { return SDL_Color{c.r, c.g, c.b, a}; }

namespace detail {

struct Theme {
  const char* id;
  unsigned top, bottom, card, card_hi, text, sub, dim, acc[4], on_accent;
  float scan;
  bool pixel;
};

inline const std::vector<Theme>& themes() {
  static const std::vector<Theme> k = {
      {"portal", 0x0A0D14, 0x121826, 0x192030, 0x263148, 0xF4F8FF, 0x9EC8F0, 0x7A89A1,
       {0xE63946, 0xF4A261, 0x2A9D8F, 0x4895EF}, 0x0A0D14, 0.10f, false},
      {"pixel", 0x1A1C2C, 0x29366F, 0x333C57, 0x566C86, 0xF4F4F4, 0x94B0C2, 0x8398B0,
       {0xB13E53, 0xEF7D57, 0x38B764, 0x41A6F6}, 0x1A1C2C, 0.12f, true},
      {"lcd", 0x9BBC0F, 0x8BAC0F, 0x8BAC0F, 0x6F8F0B, 0x0F380F, 0x306230, 0x306230,
       {0x0F380F, 0x306230, 0x0F380F, 0x306230}, 0x9BBC0F, 0.06f, false},
      {"pocket", 0xCBCBC3, 0xB2B2AA, 0xBDBDB5, 0xA4A49C, 0x202020, 0x3E3E3E, 0x5E5E5E,
       {0x8B1E3F, 0x3A3A8C, 0x202020, 0x6E6E6E}, 0xF0F0E8, 0.04f, false},
      {"redcream", 0xF1E9D2, 0xE4D9BC, 0xE8DDC2, 0xD6C7A3, 0x3A2A1E, 0x8E2C2C, 0x8A7A66,
       {0xB22222, 0xC9A227, 0x3A2A1E, 0x7A1F1F}, 0xF1E9D2, 0.04f, false},
      {"super", 0x2B2540, 0x3D3359, 0x3A3254, 0x4E4470, 0xF0EEF7, 0xC9C2E0, 0x8F86AD,
       {0xD2322D, 0xF5C518, 0x2E9E4B, 0x3C5EC9}, 0x1E1A2E, 0.08f, false},
      {"mega", 0x0B0B0B, 0x1A1A1A, 0x1E1E1E, 0x2E2E2E, 0xF2F2F2, 0xC9C9C9, 0x8A8A8A,
       {0xE4002B, 0xFFB81C, 0xB8B8B8, 0x1E64C8}, 0x0B0B0B, 0.10f, false},
      {"disc", 0x2E3138, 0x3B3F48, 0x444955, 0x585E6D, 0xF5F5F5, 0xBFC6D4, 0x8D94A3,
       {0x3EB489, 0xE0443E, 0x5B8DEF, 0xE68FC2}, 0x1E2026, 0.06f, false},
      {"swirl", 0x0E1A2B, 0x14263D, 0x1B2F4A, 0x25406A, 0xF7F9FC, 0xF5B070, 0x8CA0BD,
       {0xF57C20, 0xFFB067, 0xE85D04, 0x4AA3DF}, 0x0E1A2B, 0.06f, false},
      {"redvision", 0x000000, 0x0C0000, 0x1A0000, 0x360000, 0xFF2A2A, 0xCC1E1E, 0x8A1414,
       {0xFF0000, 0xB00000, 0xFF5050, 0x800000}, 0x000000, 0.16f, false},
      {"neon", 0x07010F, 0x12021F, 0x1B0830, 0x2C0F4D, 0xFFFFFF, 0x6EF3FF, 0x9A7FC2,
       {0xFF2BD6, 0x00E5FF, 0xFFE600, 0x7CFF4F}, 0x07010F, 0.12f, false},
      {"outrun", 0x1B0B3A, 0x4A1450, 0x2A1150, 0x431A6E, 0xFFF3E6, 0xFFB86B, 0xB08BD0,
       {0xFF3D7F, 0xFF9E3D, 0xFFD23F, 0x3DD9FF}, 0x1B0B3A, 0.10f, false},
      {"amber", 0x0D0700, 0x150B00, 0x1E1200, 0x352200, 0xFFB000, 0xE09A00, 0x8A5E00,
       {0xFFB000, 0xCC8C00, 0xFFCC4D, 0x996900}, 0x0D0700, 0.18f, false},
      {"phosphor", 0x000A02, 0x001405, 0x00200A, 0x003814, 0x33FF66, 0x22CC52, 0x117A33,
       {0x33FF66, 0x22CC52, 0x99FFB3, 0x117A33}, 0x000A02, 0.18f, false},
      {"wood", 0x2A1A10, 0x3A2416, 0x4A2F1C, 0x60402A, 0xF3E6D3, 0xE8B77C, 0xA8896B,
       {0xD9542B, 0xE8A33C, 0xC08040, 0xF3E6D3}, 0x2A1A10, 0.06f, false},
  };
  return k;
}

inline std::string conf_value(const std::string& path, const std::string& key) {
  std::ifstream in(path);
  std::string line;
  std::string val;
  while (std::getline(in, line)) {
    if (line.compare(0, key.size() + 1, key + "=") == 0) {
      val = line.substr(key.size() + 1);
      while (!val.empty() && (val.back() == '\r' || val.back() == ' ')) val.pop_back();
    }
  }
  return val;
}

}  // namespace detail

// classic: the app's own colours, kept when PortalRetro is not in use.
// PORTAL_RETRO=1/0 in the environment overrides the detection (PC tests).
inline Look load(const std::string& sd_root, const Look& classic) {
  const std::string conf = sd_root + "/PortalOS/portal.conf";
  bool retro = detail::conf_value(conf, "boot_ui") == "brick";
  {
    std::ifstream dev(sd_root + "/PortalOS/ota_device.txt");
    std::string d;
    if (dev >> d && d == "tg3040") retro = true;  // the Brick has only PortalRetro
  }
  if (const char* e = std::getenv("PORTAL_RETRO")) retro = e[0] == '1';
  if (!retro) return classic;

  const std::string id = detail::conf_value(conf, "brick_theme");
  const detail::Theme* th = &detail::themes()[0];
  for (const auto& t : detail::themes()) {
    if (id == t.id) th = &t;
  }
  Look l;
  l.retro = true;
  l.pixel = th->pixel;
  l.bg_top = rgb(th->top);
  l.bg_bottom = rgb(th->bottom);
  l.scanlines = th->scan;
  for (int i = 0; i < 4; ++i) l.accent[i] = rgb(th->acc[i]);
  l.on_accent = rgb(th->on_accent);
  const SDL_Color card = rgb(th->card), card_hi = rgb(th->card_hi);
  l.bg = l.bg_top;
  l.header = alpha(l.bg_top, 0);
  l.title = rgb(th->text);
  l.text = rgb(th->text);
  l.sub = rgb(th->sub);
  l.dim = rgb(th->dim);
  l.panel = card;
  l.panel_border = alpha(card, 0);
  l.card_hi = card_hi;
  l.select = mix(card_hi, l.accent[1], 0.35f);
  l.tab_on = l.accent[1];
  l.tab_on_text = l.on_accent;
  l.tab_off = card;
  l.tab_off_text = l.sub;
  l.good = l.accent[2];
  l.info = l.accent[3];
  l.warn = l.accent[1];
  l.bad = l.accent[0];
  l.track = mix(card, l.bg_top, 0.5f);
  l.fill = l.accent[3];
  l.footer = alpha(l.bg_bottom, 0);
  l.footer_text = l.dim;
  l.overlay = alpha(l.bg_top, 200);
  l.dialog = card;
  return l;
}

// The UI font: the pixel font with Pixel 16, else PortalSans.
inline std::vector<std::string> font_paths(const Look& l, const std::string& sd_root) {
  std::vector<std::string> p;
  if (l.pixel) p.push_back(sd_root + "/PortalOS/assets/fonts/PixelifySans.ttf");
  p.push_back(sd_root + "/PortalOS/assets/fonts/PortalSans.ttf");
  p.push_back("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf");
  p.push_back("/usr/share/fonts/TTF/DejaVuSans.ttf");
  p.push_back("/usr/trimui/res/skin/font.ttf");
  return p;
}

inline void fill(SDL_Renderer* r, int x, int y, int w, int h, SDL_Color c) {
  if (c.a == 0) return;
  SDL_SetRenderDrawBlendMode(r, SDL_BLENDMODE_BLEND);
  SDL_SetRenderDrawColor(r, c.r, c.g, c.b, c.a);
  SDL_Rect rc{x, y, w, h};
  SDL_RenderFillRect(r, &rc);
}

// Full-screen background: PortalRetro's gradient with CRT lines, or bg.
inline void background(SDL_Renderer* r, const Look& l, int w, int h) {
  if (!l.retro) {
    fill(r, 0, 0, w, h, l.bg);
    return;
  }
  constexpr int kBands = 24;
  for (int i = 0; i < kBands; ++i) {
    const int y0 = h * i / kBands, y1 = h * (i + 1) / kBands;
    fill(r, 0, y0, w, y1 - y0, mix(l.bg_top, l.bg_bottom, static_cast<float>(i) / (kBands - 1)));
  }
  if (l.scanlines > 0.0f) {
    std::vector<SDL_Rect> lines;
    for (int y = 1; y < h; y += 4) lines.push_back(SDL_Rect{0, y, w, 1});
    SDL_SetRenderDrawBlendMode(r, SDL_BLENDMODE_BLEND);
    SDL_SetRenderDrawColor(r, 0, 0, 0, static_cast<Uint8>(l.scanlines * 255.0f));
    SDL_RenderFillRects(r, lines.data(), static_cast<int>(lines.size()));
  }
}

// Header of height h: PortalRetro draws the four accent lines under it.
inline void header(SDL_Renderer* r, const Look& l, int w, int h) {
  if (!l.retro) {
    fill(r, 0, 0, w, h, l.header);
    return;
  }
  for (int i = 0; i < 4; ++i) fill(r, 0, h - 8 + i * 2, w, 2, l.accent[i]);
}

// A panel / card: drop shadow (hard in the pixel look) and the card colour.
inline void panel(SDL_Renderer* r, const Look& l, int x, int y, int w, int h) {
  if (l.retro) {
    const int o = l.pixel ? 6 : 4;
    fill(r, x + o, y + o, w, h, SDL_Color{0, 0, 0, static_cast<Uint8>(l.pixel ? 150 : 70)});
  }
  fill(r, x, y, w, h, l.panel);
  if (l.panel_border.a) {
    SDL_SetRenderDrawColor(r, l.panel_border.r, l.panel_border.g, l.panel_border.b, l.panel_border.a);
    SDL_Rect rc{x, y, w, h};
    SDL_RenderDrawRect(r, &rc);
  }
}

// The focused row: PortalRetro's tinted bar with the accent strip on the left.
inline void select(SDL_Renderer* r, const Look& l, int x, int y, int w, int h, SDL_Color c) {
  fill(r, x, y, w, h, c);
  if (l.retro) fill(r, x, y + 6, 5, h - 12, l.accent[1]);
}

// A focus frame around a tile (PortalRetro only).
inline void focus(SDL_Renderer* r, const Look& l, int x, int y, int w, int h) {
  if (!l.retro) return;
  const SDL_Color c = l.accent[1];
  fill(r, x - 3, y - 3, w + 6, 3, c);
  fill(r, x - 3, y + h, w + 6, 3, c);
  fill(r, x - 3, y, 3, h, c);
  fill(r, x + w, y, 3, h, c);
}

// PC tests: PORTAL_SCREENSHOT=<file.bmp> saves frame 30 (call before
// SDL_RenderPresent); returns true then, and the app quits.
inline bool screenshot_due(SDL_Renderer* r) {
  static int frame = 0;
  const char* path = std::getenv("PORTAL_SCREENSHOT");
  if (!path || ++frame != 30) return false;
  int w = 0, h = 0;  // the whole output, not the logical size
  SDL_GetRendererOutputSize(r, &w, &h);
  SDL_Surface* s = SDL_CreateRGBSurfaceWithFormat(0, w, h, 32, SDL_PIXELFORMAT_ARGB8888);
  if (s && SDL_RenderReadPixels(r, nullptr, SDL_PIXELFORMAT_ARGB8888, s->pixels, s->pitch) == 0) SDL_SaveBMP(s, path);
  if (s) SDL_FreeSurface(s);
  return true;
}

}  // namespace portal_retro
