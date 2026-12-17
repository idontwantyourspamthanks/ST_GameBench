# Atari ST hardware

[Open the 520STfm gallery](gallery/index.html) · [Contact sheet](gallery/contact-sheet.jpg)

The gallery includes 12 studio views at 2880 × 1800. Open a photograph and use the arrow keys to browse or Escape to return. To render again from this directory, run `blender -b studio.blend --python-exit-code 1 -P gallery.py`. Append `-- 01-520stfm` for a single view or `-- --proof` for small previews in `/tmp/st-proofs`. The script adjusts the lighting, camera and staging in memory and leaves the Blender files untouched.

Open [studio.blend](studio.blend) in Blender 5.0 or later and render with Cycles. The scene uses relative links to seven model files. Keep their folders together. [Studio render](studio.jpg) · [Detail views](details.jpg) · [SC1224 cabinet and controls](atari-sc1224/sc1224-details.jpg)

[UK 520STFM](atari-st/uk-stfm.jpg) · [UK key legends, badge and ports](atari-st/uk-details.jpg) · [Floppy drive and STM1 side views](drive-and-mouse.jpg) · [Rear panel and STM1 profiles](rear-and-mouse.jpg) · [Underside and controller sockets](atari-st/underside.jpg) · [Before and after](atari-st/profile.jpg) · [Side view against reference](atari-st/side-comparison.jpg)

[Overhead comparison](atari-st/top-comparison.jpg) · [Interactive overlay](atari-st/top-comparison.html) · [Top render](atari-st/top-520stfm.jpg) · [Rear vent curve](atari-st/rear-curve.jpg)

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

## Case profile

All four variants retain the 470 mm width, front edge and keyboard layout. The 290 mm depth follows the 1040 ST records at [MNWr](https://muzeumcyfrowe.mnwr.pl/en/exhibit/atari-st-1040-computer) and [Computermuseum](https://computermuseum.wordpress.com/2006/04/25/1040-stf/). The 13° keyboard slope, 138 mm rear housing and 113 mm vent field are estimates from the [Vintage Computer Museum 520STFM photographs](https://vintagecomputermuseum.com/collection/atari-520stfm/). The fins stay flat until the last 3.5 mm, then round over into vertical ends. The radius is estimated from the [rear view](atari-st/reference-photos/french-keyboard-version/s-l960n.jpg). The F-key surround reaches the rear deck at a shared height of 63 mm.

## UK keyboard and connectors

The [UK keyboard photograph](atari-st/reference-photos/s-l960a.jpg) and [UK layout table](https://tho-otto.de/keyboards/) show the shifted punctuation and the key next to Return. The regular key edges sit approximately 9 mm above the deck, estimated from the photographs. The overhead photo gives an estimated 7 mm horizontal repeat for the diagonal vents, 29.4 mm pitch for F1–F10 and a 99 × 10 mm badge footprint including its slanted ends. The badge uses one continuous satin aluminium finish, with lettering based on the [badge close-up in this overhead photograph](atari-st/reference-photos/Atari_1040_STFM.jpg). The STFM and STE share the same MIDI, monitor and floppy socket patterns, shown in [Atari's connector drawings](https://www.atarimuseum.de/archiv/tech/sm_ste.pdf#page=16).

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

- The [UK 520STFM rear photographs at Ian’s Retro Museum](https://iansretromuseum.co.uk/computers/ataristfm/) guide port spacing, connector finishes and moulded legends. The extra toggle by the modem connector is a modification and is omitted. Panel positions and material roughness are visual estimates.
- The [UK base photograph](https://iansretromuseum.co.uk/computers/ataristfm/gfx1/l04.jpg), [rating plate](https://iansretromuseum.co.uk/computers/ataristfm/gfx1/l05.jpg) and [controller socket detail](https://iansretromuseum.co.uk/computers/ataristfm/gfx1/l06.jpg) guide the underside. Viewed from below with the keyboard edge nearest, port 1 is on the left and port 0 accepts the mouse or a joystick. The four variants share the 520STFM plate layout, with model-specific text and a blank serial field. The feet sit on bosses to accommodate the original model’s taper.
- The UK museum machine has a replacement disk drive. The model uses the small slanted eject button in the [Atari Museum comparison](https://www.atarimuseum.de/bilder/st/1040st_oldnew.JPG) and the [project close-up](atari-st/reference-photos/french-keyboard-version/s-l960e.jpg). The 102 × 25 mm opening accommodates a 95 mm disk slot.
- The [STe field service manual, figures 1-2 to 1-5](https://www.atarimuseum.de/archiv/tech/sm_ste.pdf#page=7) shows the left and rear ports. The [enhanced joystick connector reference](https://www.hardwarebook.info/Atari_Enhanced_Joystick) identifies the high-density female connectors. Both memory sizes share the UK keyboard and case within each family.
- The [ST Action Discovery Pack advert](https://www.atarimania.com/mags/pdf/atari_st_action_30.pdf#page=60) lists the CX40. Bundle contents varied. The joystick follows the [CX40 dimensions](https://www.dimensions.com/element/atari-cx40-joystick) and the [Atari museum photo](https://atari-computermuseum.de/bilder/2600/cx40_1.jpg).
- The [Atari peripheral archive](https://atarimuseum.de/st_peri.htm), [mouse measurements](https://williamthorup.com/atari-st-hardware-measurements/) and [local mouse photo](atari-mouse/s-l960.jpg) informed the STM1. The [STM1 photograph](https://www.atarimuseum.de/bilder/st/stm1.jpg) shows the rolled shoulders. The side view in [The Backoffice video](https://www.youtube.com/watch?v=O2PlfpM-mH0) gives an estimated 11° downward slope from the hinge towards the cable.
- The [SC1224 chassis comparison](https://wiki.retrotechcollection.com/Atari_SC1224) identifies the Goldstar version. The [front](atari-sc1224/reference-photos/dsc_0060-1.webp), [thumbwheels](atari-sc1224/reference-photos/dsc_0058-1.webp), [rear connections](atari-sc1224/reference-photos/dsc_0056-2.webp) and [June 1986 plate](atari-sc1224/reference-photos/dsc_0057-2.webp) follow the Korean example. The rear plate retains the photographed serial and 220 V markings. The cabinet silhouette and CRT curvature are unchanged. The [computer photographs](atari-st/reference-photos/) informed the key layout, drive, fins and case details.
