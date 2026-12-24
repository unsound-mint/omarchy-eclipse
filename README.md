# Eclipse Keyboard for Omarchy

Profiles and lighting of a Dark Project keyboard, in the Omarchy bar. Click the keyboard icon to switch the profile or change brightness, effect and color. Right-click it to go to the next profile.

![The widget open under the bar, with profiles, brightness, effects and colors](preview.png)

One swatch is the accent color of your Omarchy theme. Turn on `followTheme` and the keyboard takes the new accent each time you change the theme.

## Install

The widget works through [Eclipse](https://github.com/patryksztuczka/eclipse), the app for these keyboards, so install that first. It has to provide the `eclipse-panel` command. Then:

```bash
omarchy plugin add https://github.com/unsound-mint/omarchy-eclipse.git --enable
```

Turn on **Open at login** in Eclipse's settings. The widget changes the keyboard only while Eclipse is running; it does not need its window.

## Keyboards

Eclipse changes the models someone has checked, which are the Onionite V2 and the Fuji 87 ANSI UA for now. On other Dark Project models the widget shows the name and changes nothing.

## Settings

| Setting | Meaning |
| --- | --- |
| `showProfile` | Show the name of the active profile next to the icon |
| `followTheme` | Give the keyboard the theme's accent color when the theme changes. It does nothing while the effect picks its own colors or Eclipse is closed |

## How it works

Eclipse writes the keyboard's state to `$XDG_RUNTIME_DIR/eclipse-panel.json`, and the widget watches that file. A click runs `eclipse-panel` with a flag such as `--brightness 3`, which hands the change to the running Eclipse. The widget never touches the USB device, uses no network and does nothing while idle.

## Remove

```bash
omarchy plugin remove unsound-mint.eclipse
```

## License

MIT
