import test from 'node:test';
import assert from 'node:assert/strict';
import {parseGridPaste,parseGridPasteValue} from '../ui.mjs';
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
