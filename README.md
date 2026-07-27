# This fork

This is an AI-assisted fork of Enjoyable with fixes and quality-of-life improvements:

* **Stuck buttons fixed.** Button releases are now routed to the exact
  output they originally triggered, and outputs are force-released at
  every boundary (simulation off, device removal, app activation,
  quit). Modifier buttons like R1 no longer get stuck “down”. (75beff7)
* **Modifier keys carry flags.** Synthesized key events now carry
  the held Shift/Control/Option/Command/Fn flags, so a button mapped to
  a modifier correctly combines with other simulated keys. (3b032f1)
* **On by default.** Event simulation is enabled at launch — you can
  Disable it rather than having to Enable it every time. (bf038fa)
* **Accessibility permission prompt.** Enabling simulation now prompts
  for the required Accessibility permission when it isn’t yet granted.
  (e905a3d)
* **Modernized APIs.** Dock/menu-bar visibility switches via
  `NSApplication` activation policy instead of the deprecated
  `TransformProcessType`. (b974063)
* **Merge-mapping fix.** Merging a mapping now re-activates the merged
  mapping rather than the imported one. (7b1d133)
* **Stale devices after a failed HID start.** If `IOHIDManagerOpen` failed,
  the device list was never emptied, because only a clean stop empties it.
  The leftovers held dead device references that could never be matched and
  removed, so the next controller to connect had its index — and so the id
  its bindings are stored under — pushed up by one, leaving it unbound. The
  error path now cleans up the same way a normal stop does. (61a703b)
* **No more `(null)` bindings.** Inputs refer to their device weakly, so
  disconnecting a device while editing one of its inputs could save a binding
  under an id reading `(null)~Button 12`, which nothing can ever match. That
  write is now skipped. (617d2ee)
* **Devices log their identifiers on connect.** Bindings are stored per USB
  product id, and a controller can report a different one in each of its
  modes — so the same pad booted differently starts out unbound. The log now
  makes that visible instead of leaving you guessing. (950e4a7)
* A login-item **memory leak** has also been fixed. (d404a92)
* **Self-signing build script.** `./build.sh` now picks a stable
  “Apple Development” identity from your keychain at build time (falling
  back to ad-hoc if you don’t have one), so the granted Accessibility
  permission survives rebuilds instead of needing re-approval each time.
  No signing identity is hardcoded in the committed project.
* **Upstream build fix.** `NSAlertFirstButtonReturn` and friends are
  `const` variables rather than constant expressions, so upstream’s use
  of them as `switch` case labels fails to compile under this project’s
  `-Werror` on current SDKs. Restored as an `if`/`else` chain. (cc17c2c)

> [!TIP]
> Run `./build.sh` and you’ll hopefully get the built app in `./build` subdirectory.

## Original README below

Enjoyable is an application for Mac OS X which allows you to use
controller inputs like a mouse or keyboard.

If you've ever played a video game which only supports mouse and
keyboard input but you want to use a joystick or gamepad, then
Enjoyable will help you do that.

Enjoyable supports

 * Mapping gamepad and joystick buttons to keyboard and mouse actions
 * Fine control over mouse movement and scrolling using analog axis
   inputs
 * Automatic and dynamic switching between different input mappings
 * Downloading and sharing input presets for different applications
 * Modern OS X features like resume and automatic termination

Enjoyable is free software written by Joe Wreschnig with minor additions
by Sam Deane, and is based on the Enjoy codebase written by [Yifeng Huang](http://nongraphical.com)
and [Sam McCall](http://abstractable.net/enjoy/).

### New in 1.3

Added in 1.3 is support for a "centered" mode for mouse move.

In this mode, rather than nudging the mouse position left/right/up/down, tan analog input can be
used to set the absolute location of the mouse as a deviation from the centre of the screen. The further
the analog input is from the neutral point, the further away from the centre of the screen the mouse
gets placed. 

This is intended to be a better solution for games such as Elite: Dangerous which can map the mouse
to yaw/roll/pitch, and where it's valuable to be able to have the mouse snap back to a central point
when the input is released.

## How to Use

To start, just press a button on your joystick or gamepad, then press
the key you want to map it for. Then press the ▶ button and switch
back to your game. For more details, Enjoyable has a in-application
manual available in Help Viewer via `⌘?`.

## Requirements

* Mac OS X 10.7+
* One or more HID-compatible (e.g. USB or Bluetooth) input devices

## License

Copyright 2013 Joe Wreschnig  
          2012 Yifeng Huang  
          2009 Sam McCall, University of Otago

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

The joystick icon is from the Tango icon set and is public domain.
