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
