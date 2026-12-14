'use strict';

// Terminal input is a byte stream. Even an innocuous fragment can execute
// previous input, so never treat a command prefix as authorization.
function reviewText(req, session) {
  let text;
  switch (req.operation) {
    case 'input': {
      if(typeof req.bytes!=='string'||req.bytes.length>2048)return null;
      const raw=Buffer.from(req.bytes,'base64');
      if(!raw.length || raw.toString('base64')!==req.bytes) return null;
      try { text=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(raw); } catch { return null; }
      break;
    }
    case 'pasteReceived': text=req.uploadedPath; break;
    case 'attachmentStart':
      if(req.uploadConflict==='replace' || typeof req.attachmentName!=='string') return null;
      text=(req.uploadFolder ?? '[temporary]')+'/'+req.attachmentName+
        (req.uploadFolder==null || req.pasteUpload===true?' (paste path)':'');
      break;
    default: return null;
  }
  if(typeof text!=='string' || !text || text.length>512 ||
     /[\p{Cf}\p{Zl}\p{Zp}\x00-\x08\x0b\x0c\x0e-\x1a\x1c-\x1f\x7f-\x9f]/u.test(text)) return null;
  if(text.includes('\x1b') && !/^\x1b(\[[ABCD])?$/.test(text)) return null;
  if(/[\r\n]/.test(text.slice(0,-1))) return null;
  return 'Terminal '+session.id+'\nFolder '+JSON.stringify(session.directory)+'\nAction '+req.operation+'\n'+JSON.stringify(text);
}
module.exports={reviewText};
