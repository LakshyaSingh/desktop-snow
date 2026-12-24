Santa's team is original 3D art. The shapes are sculpted in `blender/blend.metal`, the
sleigh in `blender/sleigh.py`, and Blender 5.3 grows the fur and renders the sprites the
app plays. To change it, edit those files and run, from this folder:

    swiftc -O blender/bake.swift -o blender/bake
    alias film="/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/film.py --"
    film sleigh 1200 96 /tmp/sleigh-00.png
    for i in {0..19}; do film deer 680 96 /tmp/deer-$(printf %02d $i).png $(python3 -c "print($i/20)"); done
    sips -Z 560 /tmp/sleigh-00.png --out sprites/sleigh-00.png
    for f in /tmp/deer-??.png; do sips -Z 480 $f --out sprites/; done

The Christmas tree is `blender/tree.py`: once with its lights off, and three times with
them on, each with a different third of the bulbs at their brightest, so the app can fade
between them. `glow.py` adds the soft glow; it needs ffmpeg and Python with NumPy.

    LIT=off film tree 1100 110 /tmp/tree-off.png
    for i in 0 1 2; do LIT=$i film tree 1100 110 /tmp/lit-$i.png; python3 blender/glow.py /tmp/lit-$i.png /tmp/tree-lit-$i.png; done
    for f in /tmp/tree-*.png; do sips -Z 786 $f --out tree/; done

The first, simpler team is still here in `scene.metal`; `render.swift` renders it.

The snowman is `blender/snowman.py`, down to the loops of yarn in his scarf. `VOX` is how
finely the snow is modelled; it takes about two minutes:

    VOX=.005 /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/snowman.py -- 1600 200 /tmp/snowman.png
    sips -Z 480 /tmp/snowman.png --out snowman/snowman.png
    sips -Z 480 /tmp/snowman-mound.png --out snowman/snowman-mound.png

The mound under him is a picture of its own, so it stays put when he hops.

An earlier, simpler one is still here in `snowman.metal`; `render.swift` renders it.

The frost is grown, not drawn: `frost.metal` simulates ice crystals freezing in from
two edges of a cold pane. To grow another corner (about half a minute):

    swiftc -O frost.swift -o /tmp/frost
    /tmp/frost frost.metal ice/frost-1.png 3600 27000 <any number>
