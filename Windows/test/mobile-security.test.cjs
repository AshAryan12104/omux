const {test} = require('node:test');
const assert = require('node:assert/strict');
const {reviewText} = require('../src/mobile-review.cjs');
const {account} = require('../src/account.cjs');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

test('mobile review rejects ambiguous bytes, hidden directives and overwrite requests',()=>{
  const input = s => reviewText({operation:'input',bytes:Buffer.from(s).toString('base64')},{id:'abc'});
  for (const value of ['', 'one\ntwo', 'a\u202eb', 'a\x1bb', 'a'.repeat(513), Buffer.from([255])])
    assert.equal(input(value),null);
  assert.equal(reviewText({operation:'attachmentStart',attachmentName:'a',uploadConflict:'replace'},{}),null);
  assert.match(input('pwd\r'),/abc\nFolder .*\nAction input\n"pwd\\r"/);
  assert.match(input('\r'),/\\r/);
});

test('email sign-in never provisions a new account and only accepts a verified session',async t=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'omux-auth-'));
  const calls=[];
  const auth=account(dir,{isEncryptionAvailable:()=>true,getSelectedStorageBackend:()=> 'gnome_libsecret',
    encryptString:text=>Buffer.from(text)}, {},{url:'https://example.invalid',publicKey:'test'},async (url,opt)=>{
    const body=JSON.parse(opt.body);
    calls.push({url,body});
    assert.equal(opt.redirect,'error');
    return Response.json(body.token==='123456'?{access_token:'access',refresh_token:'refresh',expires_in:3600,
      user:{id:'user',email:body.email}}:{});
  });
  t.after(()=>{auth.stop();fs.rmSync(dir,{recursive:true,force:true});});
  await auth.email('user@example.org');
  assert.deepEqual(calls[0].body,{email:'user@example.org',create_user:false});
  assert.equal(auth.state().name,undefined);
  await assert.rejects(auth.email('user@example.org','000000'));
  assert.equal(auth.state().name,undefined);
  await auth.email('user@example.org','123456');
  assert.match(calls[2].url,/\/verify$/);
  assert.equal(auth.state().name,'user@example.org');
  assert.equal(auth.authorized(),true);
});

test('trusted input expires on either clock and never implicitly approves a sensitive action',()=>{
  let wall=0, mono=0;
  const trust=require('../src/mobile-review.cjs').timedAccess(()=>wall,()=>mono);
  assert.throws(()=>trust.start(0));
  for(const minutes of [15,60,480]){
    trust.start(minutes);
    const req={operation:'input',trustedSession:trust.active().id};
    assert.equal(trust.permits(req,{}),true);
    for(const operation of ['attachmentStart','pasteReceived','commandPermission','reply'])
      assert.equal(trust.permits({...req,operation},{}),false);
    for(const session of [{attentionID:'id'},{activity:'blocked'},{requiresMacReview:true},{codexAction:'auth'}])
      assert.equal(trust.permits(req,session),false);
    assert.equal(trust.permits({operation:'input'},{}),false);
    mono+=minutes*60000;
    assert.equal(trust.permits(req,{}),false);
    trust.start(minutes);
    assert.equal(trust.permits(req,{}),false);
    wall+=minutes*60000;
    assert.equal(trust.active(),null);
    trust.start(minutes);
    trust.end();
    assert.equal(trust.active(),null);
  }
});
