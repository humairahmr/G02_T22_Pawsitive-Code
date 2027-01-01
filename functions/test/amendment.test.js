const test = require("node:test");
const assert = require("node:assert/strict");
const {amendmentPatch} = require("../lib/amendment");
const cutoff = Date.parse("2030-01-01T02:00:00Z");
const booking = {customerUid:"C", session:{when:"2030-01-08T10:00:00.000",location:"Miri"},
  deposit:{status:"paid"},balance:{status:"unpaid"},history:[{action:"Created"}]};
const input = {action:"submit", id:null, reason:"Moving", changes:{location:"Kuching",phone:"0123456789",note:"Outdoor"}};
const submit = (b=booking, data=input, time=cutoff) => amendmentPatch(b,data,"C",false,time);
const pending = {...booking,...submit()};
const id = pending.amendment.id;
const review = (action,reason,b=pending) => amendmentPatch(b,{action,id,reason},"A",true,cutoff+1);
test("inclusive seven days in Malaysia with millisecond boundary",()=>{
  assert.equal(pending.amendment.status,"pending");
  assert.throws(()=>submit(booking,input,cutoff+1));
  assert.throws(()=>submit({...booking,isCompleted:true}));
  assert.throws(()=>submit({...booking,balance:{status:"cancelled"}}));
});
test("customer ownership, allowed fields and reason",()=>{
  assert.throws(()=>submit({...booking,customerUid:"other"}));
  assert.throws(()=>submit(booking,{...input,reason:" "}));
  assert.throws(()=>submit(booking,{...input,changes:{price:1}}));
  assert.throws(()=>submit(booking,{...input,changes:{location:"Miri"}}));
  assert.throws(()=>submit(pending,{action:"approve",id}));
});
test("one pending request and stale decision protection",()=>{
  assert.throws(()=>submit(pending,{...input,id}));
  const withdrawn = {...pending,...submit(pending,{action:"withdraw",id})};
  assert.equal(withdrawn.amendment.status,"withdrawn");
  const replacement = {...withdrawn,...submit(withdrawn,{...input,id})};
  assert.throws(()=>review("approve",null,replacement));
});
test("approval only patches requested details and history",()=>{
  const patch = review("approve");
  assert.equal(patch["session.location"],"Kuching");
  assert.equal(patch.customerPhone,"0123456789");
  assert.equal(patch["session.note"],"Outdoor");
  assert.equal(patch.history.length,3);
  assert.equal(patch.deposit,undefined);
  assert.equal(patch.balance,undefined);
  assert.equal(patch.dueKey,undefined);
  assert.throws(()=>review("approve",null,{...pending,isCompleted:true}));
});
test("rejection requires explanation and leaves original intact",()=>{
  assert.throws(()=>review("reject"," "));
  const patch = review("reject","Outside service area");
  assert.deepEqual(Object.keys(patch).sort(),["amendment","history"]);
  assert.equal(patch.amendment.decision,"Outside service area");
});
