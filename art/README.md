Santa's team is original 3D art, sculpted in `scene.metal` (ray-marched shapes) and
rendered to the sprites the app plays. To change it, edit the scene and run:

    swiftc -O render.swift -o /tmp/render
    /tmp/render scene.metal sprites deer 400 4 20
    /tmp/render scene.metal sprites sleigh 440 4 1

The frost is grown, not drawn: `frost.metal` simulates ice crystals freezing in from
two edges of a cold pane. To grow another corner (about half a minute):

    swiftc -O frost.swift -o /tmp/frost
    /tmp/frost frost.metal ice/frost-1.png 3600 27000 <any number>
