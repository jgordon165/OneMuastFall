// Two game controllers, one per player (src/input.cpp): SDL's virtual
// controllers stand in for real ones. The first plays player 1 ("pad_*"),
// the second player 2 ("pad2_*"); left sticks work as d-pads; an unplugged
// controller lets go of its buttons and frees its player for the next one.
// A plain main(): no SDL2main (on Windows SDL.h would rename it SDL_main).
#define SDL_MAIN_HANDLED
#include <SDL.h>

#include <cstdio>

#include "input.h"

static int fails = 0;
#define CHECK(c)                                                         \
    do {                                                                 \
        if (!(c)) {                                                      \
            std::fprintf(stderr, "%s:%d: CHECK(%s)\n", __FILE__, __LINE__, #c); \
            ++fails;                                                     \
        }                                                                \
    } while (0)

static Input in;

static void pump() {
    in.beginFrame();
    SDL_GameControllerUpdate();
    SDL_Event e;
    while (SDL_PollEvent(&e)) in.handle(e);
}

static int attach() {
    SDL_VirtualJoystickDesc d{};
    d.version = SDL_VIRTUAL_JOYSTICK_DESC_VERSION;
    d.type = SDL_JOYSTICK_TYPE_GAMECONTROLLER;
    d.naxes = SDL_CONTROLLER_AXIS_MAX;
    d.nbuttons = SDL_CONTROLLER_BUTTON_MAX;
    d.name = "test pad";
    return SDL_JoystickAttachVirtualEx(&d);
}

static SDL_Joystick* open(int device) { return SDL_JoystickOpen(device); }

int main() {
    SDL_SetMainReady();
    if (SDL_Init(SDL_INIT_EVENTS | SDL_INIT_GAMECONTROLLER) != 0) {
        std::fprintf(stderr, "SDL_Init: %s\n", SDL_GetError());
        return 1;
    }
    int d1 = attach();
    pump();
    int d2 = attach();
    pump();
    CHECK(d1 >= 0 && d2 >= 0);
    SDL_Joystick* j1 = open(d1);
    SDL_Joystick* j2 = open(d2);

    // A on the second pad is player 2's, not player 1's
    SDL_JoystickSetVirtualButton(j2, SDL_CONTROLLER_BUTTON_A, 1);
    pump();
    CHECK(in.pressed("pad2_a") && in.down("pad2_a"));
    CHECK(!in.pressed("pad_a"));
    SDL_JoystickSetVirtualButton(j2, SDL_CONTROLLER_BUTTON_A, 0);
    pump();
    CHECK(!in.down("pad2_a"));

    // and the first pad's is player 1's
    SDL_JoystickSetVirtualButton(j1, SDL_CONTROLLER_BUTTON_B, 1);
    pump();
    CHECK(in.pressed("pad_b") && !in.pressed("pad2_b"));
    SDL_JoystickSetVirtualButton(j1, SDL_CONTROLLER_BUTTON_B, 0);
    pump();

    // the left stick is a d-pad: pushed, held, let go
    SDL_JoystickSetVirtualAxis(j2, SDL_CONTROLLER_AXIS_LEFTX, -30000);
    pump();
    CHECK(in.pressed("pad2_left") && in.down("pad2_left"));
    SDL_JoystickSetVirtualAxis(j2, SDL_CONTROLLER_AXIS_LEFTX, -31000);
    pump();
    CHECK(!in.pressed("pad2_left") && in.down("pad2_left"));
    SDL_JoystickSetVirtualAxis(j2, SDL_CONTROLLER_AXIS_LEFTX, 0);
    pump();
    CHECK(!in.down("pad2_left"));
    SDL_JoystickSetVirtualAxis(j1, SDL_CONTROLLER_AXIS_LEFTY, 30000);
    pump();
    CHECK(in.down("pad_down") && !in.down("pad2_down"));

    // unplug player 1's pad while it holds down: let go; the next pad
    // plugged in plays player 1
    SDL_JoystickClose(j1);
    SDL_JoystickDetachVirtual(d1);
    pump();
    CHECK(!in.down("pad_down"));
    int d3 = attach();
    pump();
    SDL_Joystick* j3 = open(d3);
    SDL_JoystickSetVirtualButton(j3, SDL_CONTROLLER_BUTTON_X, 1);
    pump();
    CHECK(in.pressed("pad_x") && !in.pressed("pad2_x"));

    SDL_JoystickClose(j2);
    SDL_JoystickClose(j3);
    SDL_Quit();
    if (fails) std::fprintf(stderr, "%d input check(s) failed\n", fails);
    else std::printf("input: two controllers, two players\n");
    return fails ? 1 : 0;
}
