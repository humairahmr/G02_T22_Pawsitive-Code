const test = require('node:test');
const assert = require('node:assert/strict');
const {blocker, archivedFields, requireCustomer} = require('../lib/accountDeletion');

const paid = {status:'paid', amount:50};
const cancelled = {status:'cancelled'};
const done = {deposit:paid, balance:paid, isCompleted:true};

test('requires customer role and fresh authentication at confirmation', () => {
  assert.throws(() => requireCustomer('admin', undefined, 900, 1000));
  assert.throws(() => requireCustomer('customer', 'admin', 900, 1000));
  assert.throws(() => requireCustomer('customer', undefined, 699, 1000));
  requireCustomer('customer', undefined, 699, 1000, false);
  requireCustomer('customer', undefined, 900, 1000);
});

test('blocks open sessions, outstanding balances and pending receipts', () => {
  assert.equal(blocker(done), null);
  assert.equal(blocker({...done, isCompleted:false}), 'upcoming or unfinished session');
  assert.equal(blocker({...done, balance:{status:'unpaid'}}), 'outstanding payment');
  assert.equal(blocker({...done, deposit:{status:'pendingVerification'}}), 'receipt awaiting review');
  assert.equal(blocker({...done, requiresFullPayment:true, balance:{status:'paid',amount:0}}), null);
});

test('cancelled payments need settlement review if money was collected', () => {
  assert.equal(blocker({deposit:cancelled,balance:cancelled}), null);
  const booking = {deposit:paid, balance:cancelled};
  assert.ok(blocker(booking));
  assert.ok(blocker({...booking,deposit:cancelled,history:[{toStatus:'paid'}]}));
  assert.equal(blocker({...booking, settlementResolved:true}), null);
});

test('archive patch removes personal fields and preserves payment metadata', () => {
  const patch = archivedFields({...done,history:[{actor:'Pat',note:'private',toStatus:'paid'}]},'ABC');
  assert.equal(patch.customerUid,null);
  assert.equal(patch.customerName,'Deleted customer · ABC');
  assert.equal(patch['balance.email'],'');
  assert.equal(patch['deposit.amount'],undefined);
  assert.equal(patch.history[0].toStatus,'paid');
  assert.equal(patch.history[0].note,null);
  assert.equal(patch.history[0].actor,patch.customerName);
});
