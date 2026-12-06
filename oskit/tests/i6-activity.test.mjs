import test from 'node:test';
import assert from 'node:assert/strict';
import {createOS,memoryStore} from '../core.mjs';
import {omniditeProfile} from '../profiles/omnidite.mjs';
import {tttExampleProfile} from '../profiles/ttt-example.mjs';
import {projectActivity,validate} from '../../i6/activity.mjs';
test('workspace-only source counts with no private fields or amounts',()=>{
 const os=createOS(omniditeProfile,memoryStore()),c=os.upsert('contacts',{name:'Private contact',email:'test@example.invalid',notes:'private note',status:'Active'});
 os.upsert('deals',{title:'Private deal',contactId:c.id,amount:'3456.78',status:'Proposal'});
 os.upsert('invoices',{number:'private invoice',contactId:c.id,amount:'90',status:'Overdue'});
 os.upsert('expenses',{title:'private expense',amount:'80',status:'Recorded'});
 const before=os.exportBackup(),s=projectActivity(os);
 assert.equal(s.counts.contacts.Active,1);assert.equal(s.counts.deals.Proposal,1);assert.equal(s.counts.invoices.Overdue,1);assert.equal(s.counts.expenses.Recorded,1);
 assert.equal(JSON.stringify(s).includes('Private'),false);assert.equal(JSON.stringify(s).includes('3456'),false);assert.equal(JSON.stringify(s).includes(c.id),false);
 assert.deepEqual(JSON.parse(os.exportBackup()).records,JSON.parse(before).records);
 os.selectWorkspace('aedificatus');const empty=projectActivity(os);assert.equal(empty.counts.contacts.Active,0);assert.throws(()=>validate(s,'aedificatus'));
 assert.throws(()=>projectActivity(createOS(tttExampleProfile,memoryStore())));
});
test('invalid or extended snapshots fail closed',()=>{
 const os=createOS(omniditeProfile,memoryStore()),s=projectActivity(os),w=s.workspace_id;
 assert.deepEqual(validate(s,w),s);
 for(const v of [{...s,records:[]},{...s,captured_at:'2026-02-30T00:00:00.000Z'},{...s,captured_at:new Date(Date.now()+120000).toISOString()},{...s,counts:{...s.counts,contacts:{...s.counts.contacts,Active:-1}}},{...s,counts:{...s.counts,deals:{...s.counts.deals,Won:2.5}}},{...s,counts:{...s.counts,expenses:{...s.counts.expenses,currency:'USD'}}}])assert.throws(()=>validate(v,w));
});
