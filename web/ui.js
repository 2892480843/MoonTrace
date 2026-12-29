'use strict';
const paths = {
  chart:'M3 5h10v3H3z M10 11h11v3H10z M5 17h11v3H5z',
  compare:'M3 7h17m-4-4 4 4-4 4M21 17H4m4 4-4-4 4-4',
  upload:'M12 16V3m-5 5 5-5 5 5M4 14v5a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-5',
  download:'M12 3v13m-5-5 5 5 5-5M4 15v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4',
  file:'M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z M14 2v6h6M8 12h4m-4 4h8',
  folder:'M3 19V5h6l3 3h9v11z',
  help:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0M9 9a3 3 0 1 1 5 2c-1 1-2 1-2 3m0 3h.01',
  shield:'M12 2 4 5v6q0 7 8 11 8-4 8-11V5z M8.5 12l2.5 2.5 5-5',
  down:'m6 9 6 6 6-6',left:'m15 5-7 7 7 7',right:'m9 5 7 7-7 7',
  text:'M4 5h16M4 10h12M4 15h16M4 20h9',
  braces:'M9 3Q6 3 6 6v3q0 3-3 3 3 0 3 3v3q0 3 3 3M15 3q3 0 3 3v3q0 3 3 3-3 0-3 3v3q0 3-3 3',
  timer:'M21 14a9 9 0 1 1-18 0 9 9 0 1 1 18 0M12 14l4-4M10 1h4m-2 0v4m7 2 2-2',
  layers:'m12 3 10 5-10 5L2 8z M2 12l10 5 10-5M2 16l10 5 10-5',
  cpu:'M5 5h14v14H5zM9 9h6v6H9z M9 2v3m6-3v3M9 19v3m6-3v3M2 9h3m-3 6h3m14-6h3m-3 6h3',
  wave:'M2 12h4l4-9 4 18 4-9h4',
  route:'M8 5a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0M16 19a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0M8 5h9a3.5 3.5 0 1 1 0 7H7a3.5 3.5 0 1 0 0 7h9',
  minus:'M5 12h14',plus:'M5 12h14M12 5v14',close:'M6 6l12 12M6 18 18 6',
  expand:'M8 4H4v4m12-4h4v4M4 16v4h4m12-4v4h-4',
  collapse:'M4 8h4V4m12 4h-4V4M4 16h4v4m12-4h-4v4',
  mouse:'M5 10a7 7 0 0 1 14 0v4a7 7 0 1 1-14 0z M12 7v4',
  search:'M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0m-2 5 6 6',
  focus:'M20 12a8 8 0 1 1-16 0 8 8 0 1 1 16 0M12 2v4m0 12v4M2 12h4m12 0h4M12 12h.01',
  asc:'M12 20V4m-6 6 6-6 6 6',desc:'M12 4v16m-6-6 6 6 6-6',
  edit:'m4 16 12-12 4 4-12 12H4z M14 6l4 4'
};
const icon = name => `<svg class="ico" aria-hidden="true" viewBox="0 0 24 24"><path d="${paths[name]}"/></svg>`;
const $ = id => document.getElementById(id);
const all = selector => Array.from(document.querySelectorAll(selector));
all('[data-icon]').forEach(el => { el.outerHTML = icon(el.dataset.icon); });

const palette = {
  build:    ['编译','#ffbd89','#783409','#ff9852'],
  check:    ['检查','#a7caff','#174881','#78affd'],
  generate: ['生成','#8cdecb','#115648','#40c2a4'],
  link:     ['链接','#c9b6f9','#51328b','#ad8df2'],
  test:     ['测试','#f9db84','#734c05','#f6c343'],
  other:    ['其他','#cbd5e2','#364252','#94a7bd']
};
function colors(kind) {
  const [,bg,fg,dot] = palette[kind];
  return `--bg:${bg};--fg:${fg};--dot:${dot}`;
}
const esc = value => String(value).replace(/[&<>"']/g, c =>
  ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'})[c]);
const trimNumber = (value, digits=2) => Number(value.toFixed(digits)).toString();
function timeParts(us) {
  const n = Math.abs(us);
  if (n >= 1e6) return [trimNumber(us/1e6),'s'];
  if (n >= 1000) return [trimNumber(us/1000),'ms'];
  return [trimNumber(us,3),'μs'];
}
const time = us => timeParts(us).join(' ');
const signed = n => n > 0 ? '+' : '';
const tone = n => n > 0 ? 'positive' : n < 0 ? 'negative' : '';
const threadName = t => /^\d+$/.test(t.name) ? 'Worker '+t.name.padStart(2,'0') : t.name;
function metric(label, symbol, value, unit='', css='', tip='') {
  return `<div class="metric" title="${esc(tip)}"><div class="label">${icon(symbol)}${label}</div>
    <div class="number ${css}">${value}<span class="unit">${unit}</span></div></div>`;
}
function showError(e) {
  const notice = $('notice');
  notice.innerHTML = `<span>${esc(e.message || e)}</span><button aria-label="关闭提示">${icon('close')}</button>`;
  notice.hidden = false;
  notice.querySelector('button').onclick = () => { notice.hidden = true; };
}
function pressed(button,on) {
  button.setAttribute('aria-pressed', String(on));
  button.classList.toggle('active',on);
}
function pageButtons(page,size,total) {
  const pages = Math.ceil(total/size);
  return pages <= 1 ? '' : `<button data-page="-1" aria-label="上一页" ${page===0?'disabled':''}>${icon('left')}</button>
    ${page+1} / ${pages}<button data-page="1" aria-label="下一页" ${page+1===pages?'disabled':''}>${icon('right')}</button>`;
}
const resources = JSON.parse($('resources').textContent);
$('notices').textContent = resources.notices;
const workerURL = URL.createObjectURL(new Blob([$('worker').textContent], {type:'text/javascript'}));
const worker = new Worker(workerURL);
URL.revokeObjectURL(workerURL);
let sequence = 0;
const pending = new Map();
worker.onmessage = ({data:{id,value,error}}) => {
  const p = pending.get(id);
  if (!p) return;
  pending.delete(id);
  if (error) p.reject(new Error(error));
  else p.resolve(value);
};
worker.onerror = () => {
  for (const p of pending.values()) p.reject(new Error('分析线程异常，请重新打开页面。'));
  pending.clear();
};
function ask(action,...args) {
  return new Promise((resolve,reject) => {
    const id = ++sequence;
    pending.set(id,{resolve,reject});
    worker.postMessage({id,action,args});
  });
}
const state = {
  current:null, base:null, report:null, diff:null, comparing:false, full:false,
  start:0, end:0, selected:0, kind:null, chain:false, page:0, diffPage:0,
  reduction:50, order:'self_us', descending:true
};
