let critical = new Set();
let lanes = [];
let drag;
let size = 0;

function summarize() {
  const {summary:s,graph:g,tasks,threads} = state.report;
  const jobs = s.mode === 'jobs';
  critical = new Set(g?.chain || []);
  lanes = threads.map(t => ({...t, items:[]}));
  for (const task of tasks) lanes[task.thread].items.push(task);
  const processes = new Set(threads.map(t => t.pid));
  for (const lane of lanes) {
    lane.title = (processes.size > 1 ? lane.pid+' / ' : '')+threadName(lane);
  }
  $('metrics').innerHTML =
    metric('构建总耗时','timer',...timeParts(s.wall_us),'','从首个区间开始到最后一个区间结束')+
    metric(jobs?'构建任务':'事件区间','layers',s.tasks)+
    metric(jobs?'工作线程':'活跃线程','cpu',s.threads)+
    metric('平均并行度','wave',trimNumber(s.average),'×','',`峰值 ${s.peak}，线程累计忙碌 ${time(s.work_us)}`)+
    (g?.edges ? metric('最长依赖链','route',...timeParts(g.length_us),'',`根据 ${g.edges} 条产物依赖推断，不含调度等待`)
      : metric('线程累计耗时','timer',...timeParts(s.work_us)));
  $('chain').hidden = !g?.edges;
  const kinds = new Set(tasks.map(t => t.kind));
  $('legend').innerHTML = Object.entries(palette).filter(([key]) => kinds.has(key)).map(([key,[name]]) =>
    `<button data-kind="${key}" style="${colors(key)}" aria-pressed="true" title="仅显示${name}，再次点击复原"><i class="swatch"></i>${name}</button>`).join('');
  pressed($('jobs'), jobs);
  pressed($('all'), !jobs);
  $('jobs').disabled = !tasks.some(t => t.category === 'n2::task') && !jobs && !state.full;
  $('jobs').title = $('jobs').disabled ? '未检测到 n2.task 任务' : '';
}

function concurrency(width) {
  const {activity,summary} = state.report;
  const x = t => (t-state.start)/(state.end-state.start)*width;
  const y = n => 46 - n/summary.peak*38;
  let active = 0, previous = -1;
  const commands = [];
  // Coalesce changes which would otherwise land on the same screen pixel.
  for (const level of activity) {
    if (level.start_us <= state.start) { active = level.active; continue; }
    if (level.start_us >= state.end) break;
    const pos = Math.round(x(level.start_us));
    if (pos === previous) commands.pop();
    commands.push(`H${pos}V${y(level.active)}`);
    previous = pos;
  }
  const path = `M0 ${y(active)}${commands.join('')}H${width}`;
  return `<svg viewBox="0 0 ${width} 54" preserveAspectRatio="none" aria-label="并行度，峰值 ${summary.peak}">
    <defs><linearGradient id="area" x2="0" y2="1"><stop stop-color="#ff914f" stop-opacity=".30"/><stop offset="1" stop-color="#ff914f" stop-opacity=".04"/></linearGradient></defs>
    <path d="${path}V46H0Z" fill="url(#area)"/><path d="${path}" stroke="#f47435" stroke-width="1.6" stroke-linejoin="round" fill="none"/>
  </svg>`;
}

function plotTimeline() {
  if (!state.report || state.comparing) return;
  const region = $('tracks');
  size = region.clientWidth;
  const width = Math.max(1,size-parseFloat(getComputedStyle(region).getPropertyValue('--track'))-parseFloat(getComputedStyle(region).paddingRight));
  const span = state.end-state.start;
  const zoom = state.report.summary.wall_us/span;
  $('reset').textContent = Math.round(100*zoom)+'%';
  $('out').disabled = zoom < 1.00001;
  $('in').disabled = zoom >= 127.999;
  pressed($('chain'),state.chain);
  $('clearFilters').hidden = !state.kind && !state.chain;
  all('#legend button').forEach(b => pressed(b,!state.kind || b.dataset.kind === state.kind));
  const compact = window.innerWidth<=700;
  const tickCount = Math.min(12,Math.max(2,Math.floor(width/(compact?68:95))));
  const unit = span >= 1e6 ? 1e6 : span >= 1000 ? 1000 : 1;
  const suffix = unit === 1e6 ? 's' : unit === 1000 ? 'ms' : 'μs';
  const step = span/tickCount;
  const magnitude = 10 ** Math.floor(Math.log10(step));
  const interval = magnitude*[1,2,2.5,5,10].find(n=>n*magnitude>=step);
  const times = [state.start];
  for (let t=Math.ceil(state.start/interval)*interval;t<state.end;t+=interval) {
    if (Math.min(t-state.start,state.end-t)*width/span>=(compact?43:63)) times.push(t);
  }
  times.push(state.end);
  const ticks = times.map(t => {
    return `<span class="tick" style="left:${100*(t-state.start)/span}%">${trimNumber(t/unit,2)}</span>`;
  }).join('');
  const grid = times.map(t => `<i class="guideline" style="left:${100*(t-state.start)/span}%"></i>`).join('');
  // Thread IDs do not necessarily occur in order. Preserve the original
  // index for report lookups and sort only the display copy.
  const byId = (a,b) => a.localeCompare(b, 'en', {numeric:true});
  const lines = [...lanes].sort((a,b)=>byId(a.pid,b.pid)||byId(a.tid,b.tid)).map(lane => {
    const blocks = [];
    const thin = new Set();
    for (const task of lane.items) {
      if (task.start_us >= state.end) break;
      if (task.start_us+task.duration_us <= state.start) continue;
      const x = Math.max(0,(task.start_us-state.start)/span);
      const end = Math.min(1,(task.start_us+task.duration_us-state.start)/span);
      const length = width*(end-x);
      if (length < 1 && task.id !== state.selected) {
        const pixel = Math.round(x*width)+':'+task.depth;
        if (thin.has(pixel)) continue;
        thin.add(pixel);
      }
      const text = length >= (compact?task.label.length*6+5:30) ? `<span>${esc(task.label)}</span>` : '';
      const style = `${colors(task.kind)};left:${x*100}%;width:max(1px,${(end-x)*100}%);top:${7+task.depth*34}px`;
      blocks.push(`<button data-job="${task.id}" class="block${task.id===state.selected?' selected':''}${isVisible(task)?'':' faded'}"
        aria-label="${esc(task.name)}, ${time(task.duration_us)}" style="${style}">${text}</button>`);
    }
    return `<div class="lane" style="height:${43+(lane.rows-1)*34}px">
      <div class="lane-label" title="${esc(lane.title)} · ${time(lane.busy_us)}">${icon('cpu')}<span>${esc(lane.title)}</span></div>
      <div class="plot">${grid}${blocks.join('')}</div></div>`;
  });
  region.innerHTML = `<div class="lane axis"><div class="lane-label">时间 (${suffix})</div><div class="plot">${ticks}</div></div>
    ${lines.join('')}<div class="lane activity"><div class="lane-label">${icon('wave')}并行度 <small>×${state.report.summary.peak}</small></div>
    <div class="plot">${grid}${concurrency(width)}</div></div>`;
  $('tooltip').hidden = true;
}

function viewport(center, duration) {
  const wall = state.report.summary.wall_us;
  duration = Math.min(wall,Math.max(wall/128,duration));
  state.start = Math.max(0,Math.min(wall-duration,center-duration/2));
  state.end = state.start+duration;
  plotTimeline();
}
function zoom(factor) { viewport((state.end+state.start)/2,(state.end-state.start)/factor); }
$('in').onclick = () => zoom(2);
$('out').onclick = () => zoom(0.5);
$('reset').onclick = () => zoom(0.001);
$('expand').onclick = () => {
  const on = $('timeline').classList.toggle('expanded');
  $('expand').innerHTML = icon(on?'collapse':'expand');
  $('expand').title = on?'收起时间线':'展开时间线';
  $('expand').setAttribute('aria-label',$('expand').title);
  plotTimeline();
};
$('focus').onclick = () => {
  const task = state.report.tasks[state.selected];
  viewport(task.start_us+task.duration_us/2, task.duration_us*2);
  $('tracks').querySelector('.selected')?.scrollIntoView({block:'center'});
};
new ResizeObserver(() => {
  if (size !== $('tracks').clientWidth && !state.comparing) plotTimeline();
}).observe($('tracks'));

const tracks = $('tracks');
function hover(event) {
  const tooltip = $('tooltip');
  const btn = event.target.closest('[data-job]');
  const plot = event.target.closest('.plot');
  if (!plot || drag) {tooltip.hidden=true;return;}
  const rect = plot.getBoundingClientRect();
  const ts = state.start+(event.clientX-rect.left)/rect.width*(state.end-state.start);
  if (btn) {
    const task = state.report.tasks[btn.dataset.job];
    tooltip.innerHTML = `${esc(task.name)}<small>${time(task.start_us)} → ${time(task.start_us+task.duration_us)} · 耗时 ${time(task.duration_us)}</small>`;
  } else {
    let lo=0, hi=state.report.activity.length;
    while (lo < hi) {
      const mid = (lo+hi)>>1;
      if (state.report.activity[mid].start_us <= ts) lo=mid+1;
      else hi=mid;
    }
    tooltip.textContent = time(ts)+' · 并行度 '+(state.report.activity[lo-1]?.active || 0);
  }
  tooltip.hidden=false;
  tooltip.style.left = Math.min(window.innerWidth-tooltip.offsetWidth-10,event.clientX+12)+'px';
  tooltip.style.top = Math.min(window.innerHeight-tooltip.offsetHeight-10,event.clientY+14)+'px';
}
tracks.onpointerleave = () => { $('tooltip').hidden=true; };
tracks.onpointerdown = event => {
  const plot = event.target.closest('.plot');
  if (!plot || event.button!==0 || !event.isPrimary) return;
  const rect = plot.getBoundingClientRect();
  const overlay = document.createElement('div');
  overlay.className='selection';
  overlay.style.top = tracks.scrollTop+'px';
  overlay.style.height = tracks.clientHeight+'px';
  tracks.append(overlay);
  drag = {x:event.clientX,rect,overlay,id:event.pointerId};
  $('tooltip').hidden=true;
};
tracks.onpointermove = event => {
  if (!drag) return hover(event);
  if (event.pointerId!==drag.id || Math.abs(event.clientX-drag.x)<5 && !drag.moved) return;
  drag.moved=true;
  tracks.setPointerCapture(event.pointerId);
  const end = Math.min(drag.rect.right,Math.max(drag.rect.left,event.clientX));
  drag.overlay.style.left = Math.min(drag.x,end)-tracks.getBoundingClientRect().left+'px';
  drag.overlay.style.width = Math.abs(drag.x-end)+'px';
};
function stopDrag(event) {
  if (!drag || drag.id!==event.pointerId) return;
  const {x,rect,overlay,moved} = drag;
  drag = null;
  overlay.remove();
  if (moved && event.type==='pointerup') {
    const offset = t => state.start + Math.min(1,Math.max(0,(t-rect.left)/rect.width))*(state.end-state.start);
    const a=offset(x), b=offset(event.clientX);
    if (Math.abs(x-event.clientX)>=5) viewport((a+b)/2,Math.abs(a-b));
  }
}
window.addEventListener('pointerup',stopDrag);
window.addEventListener('pointercancel',stopDrag);
tracks.ondblclick = () => zoom(0.001);
tracks.onclick = event => {
  const button=event.target.closest('[data-job]');
  if (button) selectTask(Number(button.dataset.job));
};
