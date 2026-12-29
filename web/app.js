function renderWarnings() {
  const items=[...state.report.warnings];
  if (state.comparing && state.diff) {
    items.push(...state.diff.baseline_warnings.map(w => '基线 · '+w));
  }
  $('warnings').hidden=!items.length;
  $('warnings').innerHTML=items.length ? `<details><summary>部分记录存在异常，请先核对数据</summary>${items.map(v => '<div>'+esc(v)+'</div>').join('')}</details>` : '';
}

function showReport() {
  const {current, report,comparing}=state;
  $('fileName').textContent=current.name;
  $('fileName').title=current.name;
  $('sourceTag').textContent=current.sample==='self-build'?'实测数据':current.sample?'示例数据':'本地文件';
  $('analysis').hidden=comparing;
  $('comparison').hidden=!comparing;
  for (const [id,active] of [['analysisTab',!comparing],['compareTab',comparing]]) {
    $(id).classList.toggle('active',active);
    if (active) $(id).setAttribute('aria-current','page');
    else $(id).removeAttribute('aria-current');
  }
  $('save').disabled=comparing&&!state.diff;
  renderWarnings();
  if (comparing) return showComparison();
  summarize();
  if (report.tasks.length) {
    plotTimeline();
    hotTable();
    details();
  }
}
function showComparison() {
  $('baseName').textContent=state.base?.name || '选择基线文件';
  $('nowName').textContent=state.current.name;
  $('swap').disabled=!state.base;
  if (!state.diff) {
    const failed = state.base && state.diffError;
    $('diffContent').innerHTML=`<div class="panel empty">
      <h2>${failed?'两份文件的分析模式不同':'添加基线，查看哪些任务变慢了'}</h2>
      <p>${failed?'切换到全部事件后再比较，或更换基线文件。':'建议选择相同构建目标和缓存条件下的上一次记录。'}</p>
      <button class="outline" ${failed?'id="compareAll"':'data-file="base"'}>${failed?'比较全部事件':'选择基线文件'}</button></div>`;
    return;
  }
  const d=state.diff, page=state.diffPage;
  const source=d.changes.slice(page*15,(page+1)*15);
  const table=source.map(c => {
    const variation = !c.before_count?'新增':!c.after_count?'移除':c.percent===null?'—':signed(c.percent)+trimNumber(c.percent)+'%';
    return `<tr><td title="${esc(c.name)}"><span class="swatch" style="${colors(c.kind)}"></span>${esc(c.name)}</td>
      <td>${c.before_count} → ${c.after_count}</td><td>${time(c.before_us)}</td><td>${time(c.after_us)}</td>
      <td class="${tone(c.delta_us)}">${signed(c.delta_us)}${time(c.delta_us)}</td>
      <td class="${tone(c.delta_us)}">${variation}</td></tr>`;
  }).join('');
  $('diffContent').innerHTML=`<div class="panel metrics">
    ${metric('基线耗时','timer',...timeParts(d.baseline.wall_us))}
    ${metric('当前耗时','timer',...timeParts(d.current.wall_us))}
    ${metric('总耗时变化','compare',signed(d.wall_delta_us)+timeParts(d.wall_delta_us)[0],timeParts(d.wall_delta_us)[1],tone(d.wall_delta_us))}
    ${metric('总耗时增幅','wave',signed(d.growth)+trimNumber(d.growth),'%',tone(d.growth))}
    </div><div class="panel compare-table">
    <div class="subhead"><h2>任务耗时变化</h2><span class="count">${d.changes.length}</span><div class="spacer"></div><small>按累计自身耗时的变化降序排列</small></div>
    <div class="table-scroll"><table><thead><tr><th>任务名称</th><th>次数</th><th>基线</th><th>当前</th><th>变化量</th><th>变化率</th></tr></thead>
    <tbody>${table}</tbody></table></div><div class="pager">${pageButtons(page,15,d.changes.length)}</div></div>`;
}

const sample = key => ({name:key+'.json', sample:key, source:JSON.stringify(resources.examples[key])});
let working=false;
async function operation(job) {
  if (working) return;
  working=true;
  $('busy').hidden=false;
  $('notice').hidden=true;
  try { await job(); }
  catch (err) { showError(err); }
  finally { working=false; $('busy').hidden=true; }
}
async function computeDiff() {
  state.diff = null;
  state.diffPage = 0;
  state.diffError = null;
  if (!state.base) return;
  try { state.diff=await ask('diff'); }
  catch (error) { state.diffError=error; }
}
// Only commit UI state after the worker accepted the new record.
async function load(current,base,full,comparing) {
  const report=await ask('load_trace',current.source,0,Number(full));
  if (base) {
    try { await ask('load_trace',base.source,1,Number(full)); }
    catch (error) {
      if (state.current) await ask('load_trace',state.current.source,0,Number(state.full));
      throw error;
    }
  }
  Object.assign(state,{current,base,report,full,comparing,start:0,end:report.summary.wall_us,
    page:0,kind:null,chain:false,selected:report.hotspots[0].worst_id,order:'self_us',descending:true});
  $('query').value='';
  $('tracks').scrollTop=0;
  await computeDiff();
  showReport();
}
function useSample(key) {
  return operation(() => load(sample(key),key==='atlas-build'?sample('atlas-base'):null,false,false));
}
async function importFile(file,target) {
  if(!file) return;
  await operation(async () => {
    if(file.size>32*1024*1024) throw new Error('文件超过 32 MiB，请改用命令行分析。');
    const record={name:file.name,source:await file.text()};
    if (target==='base') {
      await ask('load_trace',record.source,1,Number(state.full));
      state.base=record;
      state.comparing=true;
      await computeDiff();
      showReport();
    } else {
      const base=state.base?.sample ? null : state.base;
      await load(record,base,false,state.comparing);
    }
  });
}
function exportReport(format) {
  operation(async () => {
    const comparison=state.comparing?state.diff:null;
    const data=format==='md' ? (await ask('markdown',Number(state.comparing))).text :
      JSON.stringify({report:state.report,comparison},null,2);
    const type = format==='md'?'text/markdown':'application/json';
    const link=document.createElement('a');
    link.href=URL.createObjectURL(new Blob([data],{type}));
    link.download='moontrace-'+(comparison?'comparison':'report')+'.'+format;
    link.click();
    setTimeout(()=>URL.revokeObjectURL(link.href),10000);
  });
}
function menuClose() {
  all('[data-menu]').forEach(b => {
    b.setAttribute('aria-expanded','false');
    $(b.dataset.menu).hidden=true;
  });
}
let fileTarget;
document.addEventListener('click',e => {
  const b=e.target.closest('button');
  const open=b?.dataset.menu && $(b.dataset.menu).hidden;
  menuClose();
  if (!b) return;
  if (open) {
    $(b.dataset.menu).hidden=false;
    b.setAttribute('aria-expanded','true');
  } else if (b.dataset.file || b.id==='upload') {
    fileTarget=b.dataset.file || 'current';
    $('file').value='';
    $('file').click();
  } else if (b.dataset.sample) useSample(b.dataset.sample);
  else if (b.dataset.export) exportReport(b.dataset.export);
  else if (b.hasAttribute('data-close')) $('help').close();
  else if (b.id==='compareAll') operation(() => load(state.current,state.base,true,true));
});
$('file').onchange=e=>importFile(e.target.files[0],fileTarget);
$('guide').onclick=()=>$('help').showModal();
$('help').onclick=e=>{if(e.target===$('help')) $('help').close();};
$('analysisTab').onclick=()=>{if(state.report){state.comparing=false;showReport();}};
$('compareTab').onclick=()=>{if(state.report){state.comparing=true;showReport();}};
$('swap').onclick=()=>operation(()=>load(state.base,state.current,state.full,true));
$('diffContent').onclick=e=>{
  const b=e.target.closest('[data-page]');
  if (b) {state.diffPage+=Number(b.dataset.page);showComparison();}
};
$('all').onclick=()=>{if(state.report.summary.mode==='jobs') operation(()=>load(state.current,state.base,true,false));};
$('jobs').onclick=()=>{if(state.full) operation(()=>load(state.current,state.base,false,false));};
window.addEventListener('keydown',e=>{
  if (e.key==='Escape' && !$('help').open) {
    menuClose();
    if ($('timeline').classList.contains('expanded')) $('expand').click();
  }
});
document.addEventListener('dragover',e=>{
  if (e.dataTransfer.types.includes('Files')) {
    e.preventDefault();
    $('drop').hidden=false;
  }
});
document.addEventListener('dragleave',e=>{if(!e.relatedTarget) $('drop').hidden=true;});
document.addEventListener('drop',e=>{
  e.preventDefault();
  $('drop').hidden=true;
  const files=e.dataTransfer.files;
  if (files.length!==1) return showError(new Error('请一次导入一个 JSON 文件。'));
  importFile(files[0],'current');
});
useSample('atlas-build');
