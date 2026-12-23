Santa's team is original 3D art. The shapes are sculpted in `blender/blend.metal`, the
sleigh in `blender/sleigh.py`, and Blender 5.3 grows the fur and renders the sprites the
app plays. To change it, edit those files and run, from this folder:

    swiftc -O blender/bake.swift -o blender/bake
    alias film="/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/film.py --"
    film sleigh 1200 96 /tmp/sleigh-00.png
    for i in {0..19}; do film deer 680 96 /tmp/deer-$(printf %02d $i).png $(python3 -c "print($i/20)"); done
    sips -Z 560 /tmp/sleigh-00.png --out sprites/sleigh-00.png
    for f in /tmp/deer-??.png; do sips -Z 480 $f --out sprites/; done

The first, simpler team is still here in `scene.metal`; `render.swift` renders it.

The frost is grown, not drawn: `frost.metal` simulates ice crystals freezing in from
two edges of a cold pane. To grow another corner (about half a minute):

    swiftc -O frost.swift -o /tmp/frost
    /tmp/frost frost.metal ice/frost-1.png 3600 27000 <any number>
