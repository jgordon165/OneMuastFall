#include "input.h"

#include <cctype>

std::string Input::keyName(SDL_Keycode k) {
    std::string n = SDL_GetKeyName(k);
    for (auto& c : n) c = char(std::tolower(static_cast<unsigned char>(c)));
    return n;
}

void Input::beginFrame() {
    pressed_.clear();
    anyPressed_ = false;
    last_.clear();
}

#ifndef OMF_XENON_LAYOUT
static const int STICK = 16000;

Input::Pad* Input::findPad(SDL_JoystickID id) {
    for (auto& p : pads_) if (p.id == id) return &p;
    return nullptr;
}

void Input::press(const std::string& n, bool down) {
    if (down && !down_[n]) {
        pressed_[n] = true;
        anyPressed_ = true;
        last_ = n;
    }
    down_[n] = down;
}

static const char* padName(Uint8 b) {
    switch (b) {
        case SDL_CONTROLLER_BUTTON_A: return "pad_a";
        case SDL_CONTROLLER_BUTTON_B: return "pad_b";
        case SDL_CONTROLLER_BUTTON_X: return "pad_x";
        case SDL_CONTROLLER_BUTTON_Y: return "pad_y";
        case SDL_CONTROLLER_BUTTON_START: return "pad_start";
        case SDL_CONTROLLER_BUTTON_BACK: return "pad_back";
        case SDL_CONTROLLER_BUTTON_DPAD_UP: return "pad_up";
        case SDL_CONTROLLER_BUTTON_DPAD_DOWN: return "pad_down";
        case SDL_CONTROLLER_BUTTON_DPAD_LEFT: return "pad_left";
        case SDL_CONTROLLER_BUTTON_DPAD_RIGHT: return "pad_right";
        case SDL_CONTROLLER_BUTTON_LEFTSHOULDER: return "pad_l";
        case SDL_CONTROLLER_BUTTON_RIGHTSHOULDER: return "pad_r";
        default: return nullptr;
    }
}

#endif

void Input::handle(const SDL_Event& e) {
    switch (e.type) {
        case SDL_KEYDOWN: {
            std::string n = keyName(e.key.keysym.sym);
            if (!e.key.repeat) {
                pressed_[n] = true;
                anyPressed_ = true;
                last_ = n;
            }
            down_[n] = true;
            break;
        }
        case SDL_KEYUP: down_[keyName(e.key.keysym.sym)] = false; break;
#ifndef OMF_XENON_LAYOUT
        // (The Xbox 360's SDL has no game-controller module: its pads arrive
        // as keyboard keys, platform/xenon/sdl/SDL_xenon_video.c.)
        case SDL_CONTROLLERDEVICEADDED: {
            SDL_GameController* gc = SDL_GameControllerOpen(e.cdevice.which);
            if (!gc) break;
            SDL_JoystickID id = SDL_JoystickInstanceID(SDL_GameControllerGetJoystick(gc));
            if (findPad(id)) { SDL_GameControllerClose(gc); break; }   // already open
            auto taken = [&](int slot) {
                for (auto& p : pads_) if (p.slot == slot) return true;
                return false;
            };
            int want = SDL_GameControllerGetPlayerIndex(gc);
            int slot = (want == 0 || want == 1) && !taken(want) ? want : !taken(0) ? 0 : !taken(1) ? 1 : 2;
            pads_.push_back({gc, id, slot});
            break;
        }
        case SDL_CONTROLLERDEVICEREMOVED:
            for (size_t i = 0; i < pads_.size(); ++i) {
                if (pads_[i].id != e.cdevice.which) continue;
                // let go of whatever it was holding
                const std::string pre = padPrefix(pads_[i].slot);
                for (auto& kv : down_) if (kv.first.rfind(pre, 0) == 0) kv.second = false;
                SDL_GameControllerClose(pads_[i].gc);
                pads_.erase(pads_.begin() + long(i));
                break;
            }
            break;
        case SDL_CONTROLLERBUTTONDOWN:
        case SDL_CONTROLLERBUTTONUP: {
            Pad* p = findPad(e.cbutton.which);
            if (const char* n = padName(e.cbutton.button))
                press(padPrefix(p ? p->slot : 0) + (n + 4), e.type == SDL_CONTROLLERBUTTONDOWN);   // n + 4: past "pad_"
            break;
        }
        case SDL_CONTROLLERAXISMOTION: {
            Pad* p = findPad(e.caxis.which);
            if (!p) break;
            const int v = e.caxis.value;
            const int dir = v > STICK ? 1 : v < -STICK ? -1 : 0;
            const std::string pre = padPrefix(p->slot);
            if (e.caxis.axis == SDL_CONTROLLER_AXIS_LEFTX && dir != p->sx) {
                if (p->sx) press(pre + (p->sx < 0 ? "left" : "right"), false);
                if (dir) press(pre + (dir < 0 ? "left" : "right"), true);
                p->sx = dir;
            } else if (e.caxis.axis == SDL_CONTROLLER_AXIS_LEFTY && dir != p->sy) {
                if (p->sy) press(pre + (p->sy < 0 ? "up" : "down"), false);
                if (dir) press(pre + (dir < 0 ? "up" : "down"), true);
                p->sy = dir;
            }
            break;
        }
#endif
        default: break;
    }
}

bool Input::down(const std::string& name) const {
    auto it = down_.find(name);
    return it != down_.end() && it->second;
}

bool Input::pressed(const std::string& name) const {
    auto it = pressed_.find(name);
    return it != pressed_.end() && it->second;
}
