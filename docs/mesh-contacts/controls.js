'use strict';
const settings=(()=>{
 const $=id=>document.getElementById(id);
 const atlas=JSON.parse($('data').textContent);
 const {states,ticks,initial}=atlas;
 const fr=document.documentElement.lang==='fr';
 const l=(a,b)=>fr?a:b;
 const fmt=new Intl.NumberFormat(fr?'fr-FR':'en',{maximumFractionDigits:2});
 const num=v=>fmt.format(v);
 const config=[
  [l('Pivot','Pivot'),'°',
   l('Angle maximal de rotation du limbe autour de son point d’attache. À 0°, la rotation est désactivée.',
     'Maximum rotation about the attachment point. Set it to 0° to disable rotation.')],
  [l('Flexion','Bending'),'°',
   l('Angle maximal de flexion locale. À 0°, le limbe reste rigide pendant le pivot.',
     'Maximum local bend angle. At 0° the blade stays rigid as it pivots.')],
  [l('Déplacement','Shift cap'),'%',
   l('Limite de déplacement en proportion de la longueur de la nervure de chaque feuille.',
     'Limit on vertex movement as a percentage of each leaf’s midrib length.')],
  [l('Déformation','Edge strain'),'%',
   l('Allongement ou raccourcissement maximal des arêtes du maillage pendant la flexion.',
     'Maximum relative stretch or compression of each mesh edge during bending.')],
  [l('Poids w','Weight w'),'',
   l('Coût ajouté de w × Σ (déplacement max. par feuille / longueur de sa nervure)².',
     'Added cost of w × Σ (peak movement per leaf / midrib length)².')]
 ];
 const labels=[l('Paires restantes','Pairs left'),l('Feuilles modifiées','Leaves moved'),l('Dépl. maximal','Peak shift'),
               l('Contacts fruits','Fruit contacts'),l('Pivot / flexion','Pivoted / bent'),l('Dépl. RMS','RMS shift')];
 const definitions=[
  l('Paires de limbes qui se touchent encore sur l’arbre.','Pairs of leaf blades still in contact on the tree.'),
  l('Chaque feuille modifiée compte une fois.','Each moved leaf counts once.'),
  l('Déplacement maximal d’un sommet de limbe.','Largest displacement of any leaf vertex.'),
  l('Paires feuille–fruit en contact.','Leaf–fruit pairs in contact.'),
  l('Nombre de feuilles qui pivotent ou fléchissent. Une feuille peut faire les deux.','Counts of pivoted and bent leaves. One leaf can do both.'),
  l('Moyenne quadratique des déplacements de tous les sommets des limbes.','Root mean square displacement across all vertices of all blades.')
 ];
 const message=l('Cliquez sur un point pour afficher un des '+states.length+' calculs sur le caféier entier. Le point cerclé indique le réglage choisi.',
   'Select a dot to load one of '+states.length+' whole-tree runs. The ring marks the current settings.');
 $('scope').textContent=l('Caféier Rubi','Rubi coffee tree');
 $('intro').textContent=l('2 618 feuilles · 603 cerises','2,618 leaves · 603 cherries');
 $('defaults').textContent=l('Réglages initiaux','Defaults');
 $('hint').textContent=message;
 const readings=labels.map((label,i)=>{
   const tile=document.createElement('div'),title=document.createElement('span'),val=document.createElement('strong');
   tile.title=definitions[i];title.textContent=label;
   val.setAttribute('aria-label',definitions[i]);tile.append(title,val);$('stats').append(tile);
   return val;
 });
 const defaults=ticks.map((values,i)=>i===4?0:values.length-1);
 const byKey=new Map(states.map(r=>[r.params.join(','),r]));
 const current=defaults.slice();
 let selected,notify;
 const sliderUI=ticks.map((values,i)=>{
   const [label,unit,help]=config[i];
   const box=document.createElement('div'),head=document.createElement('label'),value=document.createElement('output');
   const slider=document.createElement('input'),marks=document.createElement('div');
   slider.type='range';slider.id=atlas.parameterNames[i];slider.min='0';slider.max=String(values.length-1);slider.step='1';
   slider.disabled=values.length===1;
   head.htmlFor=slider.id;head.textContent=label;head.append(value);slider.setAttribute('aria-label',label);
   slider.title=help;slider.setAttribute('aria-description',help);
   box.className='slider';marks.className='marks';
   values.forEach((v,j)=>{
     const tick=document.createElement('button');tick.type='button';tick.tabIndex=-1;
     tick.textContent=num(v);tick.title=label+' · '+num(v)+unit;
     tick.style.left=(100*j/Math.max(1,values.length-1))+'%';
     tick.onclick=()=>{slider.value=j;slider.focus();slider.dispatchEvent(new Event('input'))};
     marks.append(tick);
   });
   const explain=()=>{
     const r=selected;
     const extra=i===2||i===3?l(' Maximum observé de ',' Observed peak of ')+num(100*(i===2?r.fraction:r.actual_strain))+'%.':
       i===4?l(' Ce réglage équivaut à ',' This is equivalent to ')+num(r.penalty)+l(' paire',' pair')+((fr?r.penalty>=2:r.penalty!==1)?'s.':'.'):'';
     $('hint').textContent=help+extra;
   };
   box.onmouseenter=slider.onfocus=explain;
   box.onmouseleave=slider.onblur=()=>{$('hint').textContent=message};
   slider.oninput=()=>{current[i]=+slider.value;update();explain()};
   box.append(head,slider,marks);$('sliders').append(box);
   return j=>{
     slider.value=j;
     value.value=num(values[j])+unit;
     slider.setAttribute('aria-valuetext',value.value);
     box.style.setProperty('--at',(100*j/Math.max(1,values.length-1))+'%');
     [...marks.children].forEach((el,k)=>el.classList.toggle('chosen',k===j));
   };
 });
 const svg=$('cloud');
 const high=Math.max(10,Math.ceil(Math.max(...states.map(s=>s.peak))/10)*10);
 const bottom=Math.min(initial-1,...states.map(s=>s.hits));
 let width=270,height=120;
 const x=r=>20+(r.peak/high)*(width-33),y=r=>height-29-(height-50)*(r.hits-bottom)/(initial-bottom);
 const title=l('Paires restantes','Pairs left');
 const axis=l('Déplacement maximal (mm)','Peak shift (mm)');
 svg.setAttribute('aria-label',title+' · '+axis+'. '+l('Flèches pour changer de point.','Use arrow keys to select a point.'));
 const draw=(tag,attrs,text='')=>{
  const el=document.createElementNS(svg.namespaceURI,tag);
  for(const [k,v] of Object.entries(attrs))el.setAttribute(k,v);
  el.textContent=text;svg.append(el);return el;
 };
 const dots=[...new Map(states.map(r=>[[r.peak,r.hits].join(','),r])).values()].sort((a,b)=>a.peak-b.peak||a.hits-b.hits);
 function description(r){return title+' '+r.hits+' · '+num(r.peak)+' mm'}
 let ring;
 function place(r){
   ring.setAttribute('cx',x(r));ring.setAttribute('cy',y(r));ring.setAttribute('aria-label',description(r));
 }
 function plot(){
  width=Math.max(108,svg.clientWidth);height=Math.max(90,svg.clientHeight);
  const mobile=width<208;
  svg.setAttribute('viewBox','0 0 '+width+' '+height);
  svg.replaceChildren();
  draw('text',{x:3,y:11,'font-weight':600},title);
  draw('text',{x:width/2+3,y:height-2,'text-anchor':'middle'},mobile?l('Dépl. max. (mm)','Peak shift (mm)'):axis);
  for(const n of [bottom,Math.round((initial+bottom)/2),initial]){
    const py=y({hits:n});
    draw('path',{d:'M20 '+py+'H'+(width-13),stroke:'#cbdcd4','stroke-width':.8});
    draw('text',{x:14,y:py+3.5,'text-anchor':'end'},n);
  }
  for(const v of [0,high/2,high]){
    const px=x({peak:v});
    draw('path',{d:'M'+px+' 21V'+(height-29),stroke:'#cbdcd4','stroke-width':.8});
    draw('text',{x:px,y:height-15,'text-anchor':'middle'},num(v));
  }
  for(const r of dots){
    const dot=draw('circle',{cx:x(r),cy:y(r),r:mobile?2.45:3.3,fill:'#448972','fill-opacity':.77,stroke:'#f9fffa','stroke-width':.75});
    const hint=document.createElementNS(svg.namespaceURI,'title');hint.textContent=description(r);dot.append(hint);
  }
  ring=draw('circle',{r:mobile?4.3:5.7,stroke:'#103e37','stroke-width':2,fill:'#ffbe59','pointer-events':'none'});
  if(selected)place(selected);
 }
 plot();
 new ResizeObserver(plot).observe(svg);
 function choose(r){
   r.params.forEach((v,i)=>current[i]=ticks[i].indexOf(v));$('hint').textContent=message;update();
 }
 function closest(e){
   const pt=new DOMPoint(e.clientX,e.clientY).matrixTransform(svg.getScreenCTM().inverse());
   const dist=r=>Math.hypot(x(r)-pt.x,y(r)-pt.y);
   const d=Math.min(...dots.map(dist));
   if(d>13)return null;
   // At coincident points keep the closest settings, favouring the current run.
   const delta=r=>r.params.reduce((n,p,i)=>n+(p===selected.params[i]?0:1),0);
   return states.filter(r=>dist(r)<=d+.01).sort((a,b)=>delta(a)-delta(b))[0];
 }
 svg.onpointermove=e=>{const r=closest(e);svg.style.cursor=r?'pointer':'default';$('hint').textContent=r?description(r):message};
 svg.onpointerleave=()=>{$('hint').textContent=message};
 svg.onclick=e=>{const r=closest(e);if(r)choose(r)};
 svg.onkeydown=e=>{
   const dx={ArrowRight:1,ArrowUp:1,ArrowLeft:-1,ArrowDown:-1}[e.key];if(!dx)return;
   e.preventDefault();const i=dots.findIndex(r=>r.hits===selected.hits&&r.peak===selected.peak);
   choose(dots[(i+dx+dots.length)%dots.length]);
 };
 function update(){
   sliderUI.forEach((show,i)=>show(current[i]));
   const r=byKey.get(current.map((v,i)=>ticks[i][v]).join(','));
   selected=r;
   const values=[r.hits+' / '+initial,r.moved,num(r.peak)+' mm',r.fruits,r.rotated+' / '+r.bent,num(r.rms)+' mm'];
   readings.forEach((el,i)=>el.textContent=values[i]);
   place(r);
   if(notify)notify(r);
 }
 $('defaults').onclick=()=>{defaults.forEach((v,i)=>current[i]=v);$('hint').textContent=message;update()};
 update();
 return {atlas,run:()=>selected,subscribe:fn=>{notify=fn}};
})();
