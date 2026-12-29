function isVisible(t) {
  return (!state.kind || state.kind===t.kind) && (!state.chain || critical.has(t.id));
}
const columns = {count:'次数',total_us:'总耗时',self_us:'自身耗时'};
const perPage = 9;
let rows = [];
function hotTable() {
  const query = $('query').value.toLowerCase().trim();
  const items = state.report.hotspots.filter(h => (!state.kind || h.kind===state.kind) && h.name.toLowerCase().includes(query));
  // A repeated name can belong to different branches of the task graph.
  rows = state.chain ? state.report.graph.chain.map(id => state.report.tasks[id])
    .filter(t => isVisible(t) && t.name.toLowerCase().includes(query))
    .map(t => ({...t,total_us:t.duration_us,worst_id:t.id,count:1})) : items;
  rows.sort((a,b) => (state.descending?-1:1)*(a[state.order]-b[state.order]));
  $('total').textContent = rows.length;
  $('listTitle').textContent = state.chain ? '链上任务' : '耗时排行';
  all('[data-sort]').forEach(b => {
    const key=b.dataset.sort, active=state.order===key;
    b.innerHTML = columns[key]+(active?icon(state.descending?'desc':'asc'):'');
    b.closest('th').setAttribute('aria-sort',active?(state.descending?'descending':'ascending'):'none');
  });
  state.page=Math.min(state.page, Math.max(0,Math.ceil(rows.length/perPage)-1));
  let max = 0;
  for (const row of rows) max=Math.max(max,row.self_us);
  const current = state.report.tasks[state.selected];
  $('hotspots').innerHTML = rows.slice(state.page*perPage,(state.page+1)*perPage).map(row => {
    const selected = state.chain ? row.worst_id===state.selected : row.name===current.name && row.kind===current.kind;
    return `<tr class="${selected?'chosen':''}" style="${colors(row.kind)}" data-task="${row.worst_id}">
      <td><button class="task" title="${esc(row.name)}"><span class="swatch"></span><span>${esc(row.name)}</span></button></td>
      <td>${row.count}</td><td>${time(row.total_us)}</td>
      <td><span class="cost"><span class="bar"><i style="width:${max?100*row.self_us/max:0}%"></i></span><strong>${time(row.self_us)}</strong></span></td></tr>`;
  }).join('') || '<tr><td class="empty" colspan="4">没有匹配的任务，请调整搜索或筛选条件。</td></tr>';
  $('pagination').innerHTML = pageButtons(state.page,perPage,rows.length);
  $('pagination').hidden = rows.length<=perPage;
}
function pair(key,value) {
  return `<div><dt>${key}</dt><dd>${esc(value)}</dd></div>`;
}
async function forecast() {
  const el = $('prediction');
  if (!el) return;
  const {selected,reduction}=state;
  $('percent').textContent = reduction+'%';
  try {
    const result = await ask('simulate',selected,reduction);
    if (reduction!==state.reduction || !el.isConnected) return;
    const switched = critical.has(selected) && !result.chain.includes(selected);
    el.innerHTML = `最长链将变为 <b>${time(result.length_us)}</b>，缩短 <b>${time(result.saved_us)}</b>。${switched?'另一分支成为最长链。':''}`;
  } catch(e) { showError(e); }
}
function details() {
  const {report,selected} = state;
  const t = report.tasks[selected], g = report.graph;
  $('mobileSelection').innerHTML =
    '<i class="swatch" style="'+colors(t.kind)+'"></i><span>'+esc(t.name)+'</span><strong>'+time(t.duration_us)+'</strong>'+icon('down');
  const parents = g?.parents[selected] || [];
  const title = g?.edges && critical.has(selected) ? ' · 最长链' : '';
  let html = `<div class="task-title"><span class="chip" style="${colors(t.kind)}">${palette[t.kind][0]}${title}</span><b>${esc(t.name)}</b></div>
    <dl>${pair('开始时间',time(t.start_us))}${pair('任务耗时',time(t.duration_us))}
    ${pair('所属线程',lanes[t.thread].title)}${g?.edges?pair('时差余量',time(g.slack_us[selected])):pair('自身耗时',time(t.self_us))}</dl>`;
  if (g?.edges) {
    if (parents.length) {
      html += '<small>直接依赖</small><div class="deps">'+parents.map(id =>
        `<button data-parent="${id}" title="${esc(report.tasks[id].name)}">${esc(report.tasks[id].label)}</button>`).join('')+'</div>';
    }
    html += `<div class="sim"><label for="reduction">模拟缩短当前任务 <span id="percent"></span></label>
      <input type="range" id="reduction" min="0" max="100" step="5" value="${state.reduction}">
      <p id="prediction"></p><small>按推断的产物依赖计算，未计入等待时间。</small></div>`;
  } else {
    html += `<p class="aside-copy">${esc(t.category || '未提供事件类别')}</p>`;
    if (g) html += '<small>没有找到可匹配的产物依赖，无法推算链长。</small>';
  }
  $('details').innerHTML=html;
  if ($('reduction')) {
    $('reduction').oninput=e => { state.reduction = Number(e.target.value); forecast(); };
    forecast();
  }
}
function selectTask(id) {
  state.selected = id;
  const task = state.report.tasks[id];
  if (!isVisible(task)) {state.kind=null;state.chain=false;}
  all('.block.selected').forEach(el => el.classList.remove('selected'));
  const onScreen = task.start_us<state.end && task.start_us+task.duration_us>state.start;
  if (!onScreen) viewport(task.start_us+task.duration_us/2,state.end-state.start);
  else plotTimeline();
  hotTable();
  details();
}
function applyFilter() {
  state.page=0;
  if (!isVisible(state.report.tasks[state.selected])) {
    const next = state.report.tasks.find(isVisible);
    if (next) state.selected=next.id;
  }
  plotTimeline();
  hotTable();
  details();
}
$('legend').onclick=e => {
  const b=e.target.closest('[data-kind]');
  if(!b) return;
  state.kind=state.kind===b.dataset.kind?null:b.dataset.kind;
  state.chain=false;
  applyFilter();
};
$('chain').onclick=() => {state.chain=!state.chain;state.kind=null;applyFilter();};
$('clearFilters').onclick=() => {state.chain=false;state.kind=null;applyFilter();};
$('query').oninput=() => {state.page=0;hotTable();};
$('mobileSelection').onclick=() => {
  if ($('timeline').classList.contains('expanded')) $('expand').click();
  $('details').scrollIntoView({block:'center'});
};
all('[data-sort]').forEach(b => b.onclick=() => {
  state.descending=b.dataset.sort===state.order?!state.descending:true;
  state.order=b.dataset.sort;
  state.page=0;
  hotTable();
});
$('hotspots').onclick=e => {
  const row=e.target.closest('[data-task]');
  if(row) selectTask(Number(row.dataset.task));
};
$('details').onclick=e => {
  const button=e.target.closest('[data-parent]');
  if(button) selectTask(Number(button.dataset.parent));
};
$('pagination').onclick=e => {
  const b=e.target.closest('[data-page]');
  if (b) {state.page+=Number(b.dataset.page);hotTable();}
};
