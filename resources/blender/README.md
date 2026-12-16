# Atari ST hardware

Open [studio.blend](studio.blend) in Blender 5.0 or later and render with Cycles. The scene uses relative links to seven model files. Keep their folders together. [Studio render](studio.jpg) · [Detail views](details.jpg)

[UK 520STFM](atari-st/uk-stfm.jpg) · [UK key legends, badge and ports](atari-st/uk-details.jpg) · [Original and updated side profiles](atari-st/profile.jpg)

The 520STFM is visible by default. In the Outliner, enable the **Disable in Viewports** and **Disable in Renders** restriction columns. Disable the current computer in both columns and enable the desired one. The computers occupy the same position.

| File | Collection |
| --- | --- |
| [520STFM](atari-st/atari_520stfm.blend) | Atari_520STFM |
| [1040STFM](atari-st/atari_1040stfm.blend) | Atari_1040STFM |
| [520STE](atari-st/atari_520ste.blend) | Atari_520STE |
| [1040STE](atari-st/atari_1040ste.blend) | Atari_1040STE |
| [SC1224](atari-sc1224/atari_sc1224.blend) | Atari_SC1224 |
| [STM1 mouse](atari-mouse/atari_stm1.blend) | Atari_STM1 |
| [CX40 joystick](atari-joystick/atari_cx40.blend) | Atari_CX40 |

Append a model collection to another scene to exclude the studio lights, cameras and floor. The individual files pack their image textures. Dimensions are in metres. The fronts face negative Y and the table is at Z = 0. The peripheral leads are editable Bézier curves arranged for display. Their lengths and the small moulding details are approximate.

## UK keyboard and connectors

The [UK keyboard photograph](atari-st/reference-photos/s-l960a.jpg) and [UK layout table](https://tho-otto.de/keyboards/) show the shifted punctuation and the key next to Return. The regular key edges sit approximately 9 mm above the deck, estimated from the photographs. The function row has its own unchanged geometry. The badge uses one continuous satin aluminium finish, with lettering based on the [badge close-up in this overhead photograph](atari-st/reference-photos/Atari_1040_STFM.jpg). The STFM and STE share the same MIDI, monitor and floppy socket patterns, shown in [Atari's connector drawings](https://www.atarimuseum.de/archiv/tech/sm_ste.pdf#page=16).

## Materials

The colour target is lightly warm, unyellowed hardware under neutral light. The case is a slightly cooler grey than the keycaps. Colour and finish estimates come from photographs. No physical colour samples were measured. The ABS shaders use fine bump detail, with separate surfaces for rubber, PVC, plated contacts and brushed foil. Colour maps are sRGB. Metallic, roughness and height maps are Non-Color. Use rendered view to judge gloss, glass, decals and lighting.

To change the picture, edit the **CRT_Screen_Image** texture node in **MAT_SC1224_Screen** in the monitor file. Use a 4∶3 image with room for overscan. The model retains the existing sample picture. Save and reload the linked scene after edits.

## Rebuild

Run these commands in this folder. The build overwrites the generated Blender files, including the studio. Save hand edits separately. The generators use Blender 5.0.1, Python 3, Pillow, Arial and DejaVu fonts at the Linux paths in the texture scripts.

```sh
./rebuild.sh
blender -b studio.blend --python-expr 'import bpy; bpy.ops.render.render(write_still=True)'
```

The build runs [verify.py](verify.py) to check the packed maps, colour spaces, model variants and studio links. Run it separately with `blender -b --python-exit-code 1 -P verify.py`. To regenerate just one computer after generating textures, use `blender -b -P atari-st/scripts/build_atari_520stfm.py -- --model 1040STE`.

The monitor builder first looks for `atari-sc1224/textures/sample_screen.png`, then reuses the packed image from the existing monitor file. Keep that file when rebuilding from a clean checkout.

## Reference choices

- The [STe field service manual, figures 1-2 to 1-5](https://www.atarimuseum.de/archiv/tech/sm_ste.pdf#page=7) shows the left and rear ports. The [enhanced joystick connector reference](https://www.hardwarebook.info/Atari_Enhanced_Joystick) identifies the high-density female connectors. Both memory sizes share the UK keyboard and case within each family.
- The [ST Action Discovery Pack advert](https://www.atarimania.com/mags/pdf/atari_st_action_30.pdf#page=60) lists the CX40. Bundle contents varied. The joystick follows the [CX40 dimensions](https://www.dimensions.com/element/atari-cx40-joystick) and the [Atari museum photo](https://atari-computermuseum.de/bilder/2600/cx40_1.jpg).
- The [Atari peripheral archive](https://atarimuseum.de/st_peri.htm), [mouse measurements](https://williamthorup.com/atari-st-hardware-measurements/) and [local mouse photo](atari-mouse/s-l960.jpg) informed the STM1.
- The [SC1224 chassis comparison](https://wiki.retrotechcollection.com/Atari_SC1224) identifies the Goldstar version. The side controls and captive lead correspond to the Korean monitor in the [local reference photos](atari-sc1224/reference-photos/). The [computer photographs](atari-st/reference-photos/) informed the key layout, drive, fins and case details.
