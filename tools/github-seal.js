import nacl from "tweetnacl"; import { blake2b } from "blakejs";
const b64d=s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0));
const b64e=u=>{let s="";u.forEach(c=>s+=String.fromCharCode(c));return btoa(s)};
// libsodium crypto_box_seal, as GitHub secrets expect
window.__sealForGitHub=(pkB64,text)=>{const pk=b64d(pkB64);const e=nacl.box.keyPair();const n=new Uint8Array(blake2b(new Uint8Array([...e.publicKey,...pk]),null,24));const c=nacl.box(new TextEncoder().encode(text),n,pk,e.secretKey);return b64e(new Uint8Array([...e.publicKey,...c]))};
