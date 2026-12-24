// SPDX-License-Identifier: GPL-2.0-only
// The smallest program that needs what Minecraft needs from the system, on the same LWJGL libraries:
// an SDL window with an OpenGL 3.3 core context, keyboard and mouse events, and an OpenAL output device.

import org.lwjgl.openal.ALC10;
import org.lwjgl.openal.EnumerateAllExt;
import org.lwjgl.opengl.GL;
import org.lwjgl.opengl.GL11;
import org.lwjgl.sdl.SDL_Event;
import org.lwjgl.system.Configuration;
import org.lwjgl.system.FunctionProvider;
import org.lwjgl.system.MemoryStack;

import java.nio.ByteBuffer;
import java.nio.IntBuffer;

import static org.lwjgl.sdl.SDLError.SDL_GetError;
import static org.lwjgl.sdl.SDLEvents.*;
import static org.lwjgl.sdl.SDLInit.*;
import static org.lwjgl.sdl.SDLVideo.*;

public final class WindowProbe {
    private static final int WIDTH = 640;
    private static final int HEIGHT = 360;
    private static final int FRAME_PAUSE_MS = 50;

    private int keys;
    private int buttons;
    private int motions;

    public static void main(String[] args) throws InterruptedException {
        Configuration.OPENGL_EXPLICIT_INIT.set(true);
        int seconds = args.length > 0 ? Integer.parseInt(args[0]) : 30;
        probeSound();
        new WindowProbe().probeWindow(seconds);
    }

    private static void say(String line) {
        System.out.println("PROBE " + line);
        System.out.flush();
    }

    private static void probeSound() {
        long device = ALC10.alcOpenDevice((ByteBuffer) null);
        if (device == 0) {
            say("sound FAIL no OpenAL device");
            return;
        }
        // the plain device specifier always reads "OpenAL Soft"; only this one names the output behind it
        say("sound ok " + ALC10.alcGetString(device, EnumerateAllExt.ALC_ALL_DEVICES_SPECIFIER));
        ALC10.alcCloseDevice(device);
    }

    private void probeWindow(int seconds) throws InterruptedException {
        if (!SDL_Init(SDL_INIT_VIDEO)) {
            say("window FAIL SDL_Init " + SDL_GetError());
            return;
        }
        say("video driver " + SDL_GetCurrentVideoDriver());
        SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
        SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 3);
        SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_CORE);
        long window = SDL_CreateWindow("Window probe", WIDTH, HEIGHT, SDL_WINDOW_OPENGL);
        if (window == 0) {
            say("window FAIL SDL_CreateWindow " + SDL_GetError());
            return;
        }
        long context = SDL_GL_CreateContext(window);
        if (context == 0) {
            say("window FAIL SDL_GL_CreateContext " + SDL_GetError());
            return;
        }
        GL.create((FunctionProvider) name -> SDL_GL_GetProcAddress(name));
        GL.createCapabilities();
        say("window ok");
        say("gl version " + GL11.glGetString(GL11.GL_VERSION));
        say("gl renderer " + GL11.glGetString(GL11.GL_RENDERER));
        render(window, seconds);
        SDL_DestroyWindow(window);
        SDL_Quit();
    }

    private void render(long window, int seconds) throws InterruptedException {
        long start = System.nanoTime();
        long end = start + seconds * 1_000_000_000L;
        int frames = 0;
        try (MemoryStack stack = MemoryStack.stackPush()) {
            SDL_Event event = SDL_Event.malloc(stack);
            IntBuffer width = stack.mallocInt(1);
            IntBuffer height = stack.mallocInt(1);
            while (System.nanoTime() < end) {
                drainEvents(event);
                SDL_GetWindowSizeInPixels(window, width, height);
                paint(width.get(0), height.get(0));
                SDL_GL_SwapWindow(window);
                if (++frames == 1) {
                    say("first frame error=" + GL11.glGetError());
                }
                Thread.sleep(FRAME_PAUSE_MS);
            }
        }
        say("frames " + frames);
        say("input keys=" + keys + " buttons=" + buttons + " motions=" + motions);
    }

    private void drainEvents(SDL_Event event) {
        while (SDL_PollEvent(event)) {
            int type = event.type();
            if (type == SDL_EVENT_KEY_DOWN) {
                say("key " + event.key().scancode());
                keys++;
            } else if (type == SDL_EVENT_MOUSE_BUTTON_DOWN) {
                say("button " + event.button().button());
                buttons++;
            } else if (type == SDL_EVENT_MOUSE_MOTION) {
                motions++;
            }
        }
    }

    // Four flat quadrants (red, green, blue, white) so a screenshot can be judged by pixel colour.
    private static void paint(int width, int height) {
        float[][] colours = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}, {1, 1, 1}};
        GL11.glEnable(GL11.GL_SCISSOR_TEST);
        for (int i = 0; i < colours.length; i++) {
            GL11.glScissor((i % 2) * width / 2, (i / 2) * height / 2, width / 2, height / 2);
            GL11.glClearColor(colours[i][0], colours[i][1], colours[i][2], 1);
            GL11.glClear(GL11.GL_COLOR_BUFFER_BIT);
        }
        GL11.glDisable(GL11.GL_SCISSOR_TEST);
    }
}
