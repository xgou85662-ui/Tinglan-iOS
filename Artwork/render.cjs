// Rebuild the original vector assets with Node and @resvg/resvg-js 2.6.2.
const fs = require("node:fs");
const {Resvg} = require("@resvg/resvg-js");
const source = name => fs.readFileSync(__dirname + "/" + name + ".svg", "utf8");
const write = (name, svg) => fs.writeFileSync(__dirname + "/../App/Assets.xcassets/" + name + ".png",
  new Resvg(svg).render().asPng());
const scene = source("Coast");
const moonlight = {
  F4F9F9:"0B2036", DBEEF3:"173655", FFEDD4:"524D71", FFD9A7:"DA8083",
  FF966A:"FFFDED", FFC676:"FFE5A4", FAFBF6:"718BB4", FFFFFF:"97BBE4",
  F6D5B3:"58608C", A1C8D4:"365884", FFEDDC:"A5BCDB", ADD1D2:"485886",
  "6FAABF":"2D4771","66A4B0":"384D76","33778D":"234163",
  "85CFD4":"357397", "51B3BF":"205F85", "238CA6":"17516A",
  FFF7CF:"B4DCF7",FFF3C4:"FFF8D2",FDF3DC:"9DCAE5", F3FFFF:"86CFD6",
  "388DA2":"203D5D", "236079":"102B46", "1B566C":"173451","11475F":"0B263E",
  FFFAE9:"B9D3DF", A3BEC4:"507294", F17754:"D67065", FFE29E:"FFFBA2",
  F6E6CB:"FFE5A4", "23566E":"A1C0DE", "349AAE":"17486B","267F9A":"163759","16677F":"0C263E"
};
const night = scene.replace(/#([0-9A-F]{6})/g,(match, key)=>"#"+(moonlight[key] || key))
  .replace('<circle cx="433" cy="137" r="65" fill="url(#sun)"/>',
    '<circle cx="433" cy="136" r="57" fill="#F8EED1" opacity=".045"/>' +
    '<circle cx="433" cy="136" r="48" fill="url(#sun)"/>' +
    '<path d="M544 155L414 134L416 157Z" fill="#FFE2A8" opacity=".17"/>' +
    [[186,44],[234,72],[260,48],[304,42],[335,137],[423,56],[377,47],[498,99],
     [534,110],[554,86],[242,159],[277,90],[378,152],[179,105]].map(([x,y],i)=>
       '<circle cx="'+x+'" cy="'+y+'" r="'+(i%3===0?1.6:0.85)+'" fill="#E8FFFD" opacity=".76"/>').join(""));
write("AppIcon.appiconset/Tinglan",source("Icon"));
write("Coast.imageset/Coast",scene);
write("Coast.imageset/Night",night);
