import {test} from 'node:test';
import assert from 'node:assert/strict';
import {summarizeArchive} from '../archive-model.mjs';
const fixture={
  "version": 1,
  "sourceAccount": "synthetic",
  "workspaces": [
    {
      "id": "w"
    }
  ],
  "folders": [
    {
      "id": "f",
      "workspaceId": "w"
    }
  ],
  "boards": [
    {
      "id": "b",
      "workspaceId": "w",
      "folderId": "f"
    }
  ],
  "groups": [
    {
      "id": "g",
      "boardId": "b"
    }
  ],
  "columns": [
    {
      "id": "b:status",
      "boardId": "b"
    }
  ],
  "items": [
    {
      "id": "i",
      "boardId": "b",
      "groupId": "g",
      "values": {
        "b:status": {
          "label": "Done"
        }
      }
    },
    {
      "id": "j",
      "boardId": "b",
      "groupId": "g",
      "parentId": "i",
      "values": {}
    }
  ],
  "updates": [
    {
      "id": "u",
      "itemId": "i"
    }
  ],
  "attachments": [
    {
      "id": "a",
      "updateId": "u",
      "state": "missing"
    }
  ]
};
test("valid graph",()=>{const a=structuredClone(fixture);(a=>{})(a);assert.equal(summarizeArchive(a).valid,true);});
test("duplicate",()=>{const a=structuredClone(fixture);(a=>a.items.push(a.items[0]))(a);assert.equal(summarizeArchive(a).valid,false);});
test("orphan",()=>{const a=structuredClone(fixture);(a=>a.items[0].groupId="bad")(a);assert.equal(summarizeArchive(a).valid,false);});
test("cycle",()=>{const a=structuredClone(fixture);(a=>a.items[0].parentId="j")(a);assert.equal(summarizeArchive(a).valid,false);});
test("unverified digest",()=>{const a=structuredClone(fixture);(a=>a.attachments[0].state="available")(a);assert.equal(summarizeArchive(a).valid,false);});
test("unknown column",()=>{const a=structuredClone(fixture);(a=>a.items[0].values.unknown=1)(a);assert.equal(summarizeArchive(a).valid,false);});
test("missing collection",()=>{const a=structuredClone(fixture);(a=>delete a.folders)(a);assert.equal(summarizeArchive(a).valid,false);});
