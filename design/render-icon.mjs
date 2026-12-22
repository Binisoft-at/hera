import { createRequire } from 'module'; const require=createRequire(import.meta.url);
const { chromium } = require('playwright'); import fs from 'fs';
const H=JSON.parse(fs.readFileSync('rings.json'));
const icon=(mac=false)=>{
 const ring=(k,w,g,p,track)=>`<path d="${H[k]}" pathLength="100" fill="none" stroke="${track}" stroke-width="${w}" stroke-linejoin="round"/>
 <path d="${H[k]}" pathLength="100" fill="none" stroke="url(#${g})" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round" stroke-dasharray="${p} 200" filter="url(#sh)"/>`;
 const body=`<rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#hi)"/>
 ${ring('a',72,'st',80,'#ffffff14')}${ring('b',72,'re',90,'#ffffff14')}
 <path d="${H.c}" fill="url(#sl)" stroke="url(#sl)" stroke-width="26" stroke-linejoin="round" filter="url(#sh)"/>`;
 const defs=`<defs>
 <linearGradient id="bg" x1="0" y1="0" x2=".6" y2="1"><stop offset="0" stop-color="#3a3350"/><stop offset=".55" stop-color="#211d33"/><stop offset="1" stop-color="#120f1e"/></linearGradient>
 <radialGradient id="hi" cx=".5" cy=".42" r=".6"><stop offset="0" stop-color="#8d7bff" stop-opacity=".28"/><stop offset="1" stop-color="#8d7bff" stop-opacity="0"/></radialGradient>
 <linearGradient id="st" x1=".9" y1="0" x2=".1" y2="1"><stop offset="0" stop-color="#ffd76a"/><stop offset=".5" stop-color="#ff9a4d"/><stop offset="1" stop-color="#ff5f6d"/></linearGradient>
 <linearGradient id="re" x1=".9" y1="0" x2=".1" y2="1"><stop offset="0" stop-color="#d9f266"/><stop offset=".55" stop-color="#5fd86f"/><stop offset="1" stop-color="#1fb58a"/></linearGradient>
 <linearGradient id="sl" x1=".2" y1="0" x2=".8" y2="1"><stop offset="0" stop-color="#b9d3ff"/><stop offset="1" stop-color="#7a6bff"/></linearGradient>
 <filter id="sh" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="10" stdDeviation="14" flood-color="#000" flood-opacity=".38"/></filter>
 <clipPath id="sq"><rect x="100" y="100" width="824" height="824" rx="186"/></clipPath>
 <filter id="ms" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="12" stdDeviation="12" flood-color="#000" flood-opacity=".35"/></filter></defs>`;
 return `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">${defs}${mac?`<g filter="url(#ms)"><g clip-path="url(#sq)"><g transform="translate(100 100) scale(.8046875)">${body}</g></g></g>`:body}</svg>`};
fs.mkdirSync('icon',{recursive:true});
fs.writeFileSync('icon/icon.svg',icon()); fs.writeFileSync('icon/icon-mac.svg',icon(true));
const b=await chromium.launch(); const p=await b.newPage({viewport:{width:1024,height:1024}});
const shot=async(svg,out,size,alpha)=>{await p.setViewportSize({width:size,height:size});await p.setContent(`<style>*{margin:0}svg{display:block;width:${size}px;height:${size}px}</style>${svg}`);await p.screenshot({path:out,omitBackground:alpha})};
await shot(icon(),'icon/icon-1024.png',1024,false);
for(const s of [16,32,64,128,256,512,1024]) await shot(icon(true),`icon/mac-${s}.png`,s,true);
for(const s of [40,60,120]) await shot(icon(),`icon/i-${s}.png`,s,false);
await b.close();
