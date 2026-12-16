const P={k:"#0d0f12",g:"#9aa3ad",d:"#1b2a33",b:"#4fd1ff",m:"#4fd1ff",r:"#e8483b"};
const ROBOT=[
".......rr.......",
".......kk.......",
"..kkkkkkkkkkkk..",
".kggggggggggggk.",
".kgddddddddddgk.",
".kgdbbddddbbdgk.",
".kgdbbddddbbdgk.",
".kgddddddddddgk.",
".kgdddmmmmdddgk.",
".kgddddddddddgk.",
".kggggggggggggk.",
"..kkkkkkkkkkkk..",
"....kggggggk....",
"..kkgggrrgggkk..",
"..kggggggggggk..",
"..kkkkkkkkkkkk.."];
const svg=document.getElementById("robot");
let blink=false,talk=false,tick=0;
function draw(){let s="";ROBOT.forEach((row,y)=>{[...row].forEach((c,x)=>{if(c===".")return;let col=c;
 if(c==="b"&&blink&&y===5)col="d";
 if(c==="m"&&talk&&tick%2&&x!==6&&x!==9)col="d";
 s+=`<rect x="${x}" y="${y}" width="1.03" height="1.03" fill="${P[col]}"/>`;});});svg.innerHTML=s;}
setInterval(()=>{tick++;if(talk)draw();},140);
setInterval(()=>{blink=true;draw();setTimeout(()=>{blink=false;draw();},160);},3200);
draw();
