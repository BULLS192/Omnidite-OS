import test from 'node:test';
import assert from 'node:assert/strict';
import {parseGridPaste,parseGridPasteValue,invertCellPatch} from '../ui.mjs';
test('bounded rectangular plain TSV',()=>{
 assert.deepEqual(parseGridPaste('a\tb\r\nc\t\r\n'),[['a','b'],['c','']]);
 assert.throws(()=>parseGridPaste('a\tb\nc'),/rectangle/);
 assert.throws(()=>parseGridPaste(Array(101).fill('a').join('\n')),/100/);
 assert.throws(()=>parseGridPaste('"quoted"'),/Quoted/);
});
test('typed paste rejects unsafe or invalid conversions',()=>{
 assert.equal(parseGridPasteValue('number','-1.25'),-1.25);
 assert.equal(parseGridPasteValue('checkbox','FALSE'),false);
 assert.equal(parseGridPasteValue('date',''),null);
 assert.throws(()=>parseGridPasteValue('number','0x10'),/number/);
 assert.throws(()=>parseGridPasteValue('date','2026-02-30'),/date/);
 assert.throws(()=>parseGridPasteValue('link','javascript:alert(1)'),/link/);
 assert.throws(()=>parseGridPasteValue('formula','1'),/Unsupported/);
});

test('committed paste inversion is reversible, retains typed null and boolean values and does not mutate input',()=>{
 const original=[{item_id:'a',column_id:'b',expected:null,value:false},{item_id:'c',column_id:'d',expected:2,value:0}];
 const before=structuredClone(original),undo=invertCellPatch(original);
 assert.deepEqual(undo,[{item_id:'a',column_id:'b',expected:false,value:null},{item_id:'c',column_id:'d',expected:0,value:2}]);
 assert.deepEqual(invertCellPatch(undo),original);
 assert.deepEqual(original,before);
});
