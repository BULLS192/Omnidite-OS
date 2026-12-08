// Original Omnidite normalized archive graph, not a raw Monday export parser.
export function validateArchive(a) {
  const errors=[];
  if(!a || a.version!==1 || typeof a.sourceAccount!=="string" || !a.sourceAccount.trim()) return ["Expected version 1 and a source account identifier"];
  const kinds=["workspaces","folders","boards","groups","columns","items","updates","attachments"];
  const indexes={};
  for(const k of kinds){
    const rows=a[k];const ids=new Map();indexes[k]=ids;
    if(!Array.isArray(rows)){errors.push(`Missing collection: ${k}`);continue;}
    for(const row of rows){
      if(!row || typeof row.id!=="string" || !row.id.trim()){errors.push(`Invalid ${k} identifier`);continue;}
      if(ids.has(row.id))errors.push(`Duplicate ${k}: ${row.id}`);
      else ids.set(row.id,row);
    }
  }
  function linked(kind,id,context){const r=indexes[kind].get(id);if(!r)errors.push(`${context}: missing ${kind} ${id}`);return r;}
  function cycle(kind,row,field){const seen=new Set([row.id]);let p=row[field];while(p!=null){if(seen.has(p)){errors.push(`${kind} ${row.id}: parent cycle`);return;}seen.add(p);p=indexes[kind].get(p)?.[field];}}
  for(const r of indexes.folders.values()){linked("workspaces",r.workspaceId,`folder ${r.id}`);if(r.parentId!=null){const p=linked("folders",r.parentId,`folder ${r.id}`);if(p&&p.workspaceId!==r.workspaceId)errors.push(`folder ${r.id}: cross-workspace parent`);}cycle("folders",r,"parentId");}
  for(const r of indexes.boards.values()){linked("workspaces",r.workspaceId,`board ${r.id}`);if(r.folderId!=null){const f=linked("folders",r.folderId,`board ${r.id}`);if(f&&f.workspaceId!==r.workspaceId)errors.push(`board ${r.id}: cross-workspace folder`);}}
  for(const k of ["groups","columns"])for(const r of indexes[k].values())linked("boards",r.boardId,`${k} ${r.id}`);
  for(const r of indexes.items.values()){
    linked("boards",r.boardId,`item ${r.id}`);const g=linked("groups",r.groupId,`item ${r.id}`);if(g&&g.boardId!==r.boardId)errors.push(`item ${r.id}: cross-board group`);
    if(r.parentId!=null){const p=linked("items",r.parentId,`item ${r.id}`);if(p&&(p.boardId!==r.boardId||p.groupId!==r.groupId))errors.push(`item ${r.id}: cross-board/group parent`);}cycle("items",r,"parentId");
    if(r.values===null||typeof r.values!=="object"||Array.isArray(r.values))errors.push(`item ${r.id}: invalid values`);
    else for(const c of Object.keys(r.values)){const col=linked("columns",c,`item ${r.id}`);if(col&&col.boardId!==r.boardId)errors.push(`item ${r.id}: cross-board column`);}
  }
  for(const r of indexes.updates.values()){linked("items",r.itemId,`update ${r.id}`);if(r.parentId!=null){const p=linked("updates",r.parentId,`update ${r.id}`);if(p&&p.itemId!==r.itemId)errors.push(`update ${r.id}: cross-item reply`);}cycle("updates",r,"parentId");}
  for(const r of indexes.attachments.values()){
    if(r.itemId==null&&r.updateId==null&&r.boardId==null)errors.push(`attachment ${r.id}: missing parent`);
    if(r.itemId!=null)linked("items",r.itemId,`attachment ${r.id}`);
    if(r.updateId!=null)linked("updates",r.updateId,`attachment ${r.id}`);
    if(r.boardId!=null)linked("boards",r.boardId,`attachment ${r.id}`);
    if(!["available","missing","unverified"].includes(r.state))errors.push(`attachment ${r.id}: invalid state`);
    if(r.state==="available"&&(!/^[a-f0-9]{64}$/i.test(r.sha256??"")||!Number.isSafeInteger(r.bytes)||r.bytes<0))errors.push(`attachment ${r.id}: missing integrity metadata`);
  }
  return errors;
}

export function summarizeArchive(a){const errors=validateArchive(a);if(errors.length)return {valid:false,errors};return {valid:true,counts:Object.fromEntries(["workspaces","folders","boards","groups","columns","items","updates","attachments"].map(k=>[k,a[k].length])),attachmentStates:Object.fromEntries(["available","missing","unverified"].map(s=>[s,a.attachments.filter(x=>x.state===s).length]))};}
