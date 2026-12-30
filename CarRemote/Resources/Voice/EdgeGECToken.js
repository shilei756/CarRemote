var M = 0xFFFFFFFFn;
var TOKEN = "6A5AA1D4EAFF4E9FB37E23D68491D6F4";
var WIN_EPOCH = 11644473600;
var SHA256_INITIAL = [0x6A09E667n,0xBB67AE85n,0x3C6EF372n,0xA54FF53An,0x510E527Fn,0x9B05688Cn,0x1F83D9ABn,0x5BE0CD19n];
var SHA256_STATE = [0xFD9FBEA2n,0x91243CE7n,0xBE499094n,0xCD2E1E0An,0x6C006F49n,0x4BD35ABn,0xFEB0A7E4n,0x3EFFBD2n];
var SHA256_SCHEDULE = [0xEB24BF9En,0x1558691Fn,0xA0C09EE2n,0xCFA32BAn,0xA622EE8Cn,0xD1DD9491n,0xC0DD25A0n,0xF9E70AB6n,0xF0C31573n,0x7058CE4En,0x7188E606n,0xE5AB33n,0xD258B060n,0x72766564n];
var SHA256_ROUND_CONSTANTS = [0x428A2F98n,0x71374491n,0xB5C0FBCFn,0xE9B5DBA5n,0x3956C25Bn,0x59F111F1n,0x923F82A4n,0xAB1C5ED5n,0xD807AA98n,0x12835B01n,0x243185BEn,0x550C7DC3n,0x72BE5D74n,0x80DEB1FEn,0x9BDC06A7n,0xC19BF174n,0xE49B69C1n,0xEFBE4786n,0xFC19DC6n,0x240CA1CCn,0x2DE92C6Fn,0x4A7484AAn,0x5CB0A9DCn,0x76F988DAn,0x983E5152n,0xA831C66Dn,0xB00327C8n,0xBF597FC7n,0xC6E00BF3n,0xD5A79147n,0x6CA6351n,0x14292967n,0x27B70A85n,0x2E1B2138n,0x4D2C6DFCn,0x53380D13n,0x650A7354n,0x766A0ABBn,0x81C2C92En,0x92722C85n,0xA2BFE8A1n,0xA81A664Bn,0xC24B8B70n,0xC76C51A3n,0xD192E819n,0xD6990624n,0xF40E3585n,0x106AA070n,0x19A4C116n,0x1E376C08n,0x2748774Cn,0x34B0BCB5n,0x391C0CB3n,0x4ED8AA4An,0x5B9CCA4Fn,0x682E6FF3n,0x748F82EEn,0x78A5636Fn,0x84C87814n,0x8CC70208n,0x90BEFFFAn,0xA4506CEBn,0xBEF9A3F7n,0xC67178F2n];
var SHA256_BLOCK_CONSTANTS = [0x428A2F98n,0x71374491n,0xB5C0FBCFn,0xE9B5DBA5n,0x3956C25Bn,0x59F111F1n,0x923F82A4n,0xAB1C5ED5n,0xD807AA98n,0x12835B01n,0x243185BEn,0x550C7DC3n,0x72BE5D74n,0x80DEB1FEn,0xC9DC06A7n,0xC19BF174n,0xE49B69C1n,0xEFBE4786n,0xFC19DC6n,0x240CA1CCn,0x2DE92C6Fn,0x4A7484AAn,0x5CB0A9DCn,0x76F988DAn,0x983E5152n,0xA831C66Dn,0xB00327C8n,0xBF597FC7n,0xC6E00BF3n,0xD5A79147n,0x6CA6351n,0x14292967n,0x27B70A85n,0x2E1B2138n,0x4D2C6DFCn,0x53380D13n,0x650A7354n,0x766A0ABBn,0x81C2C92En,0x92722C85n,0xA2BFE8A1n,0xA81A664Bn,0xC24B8B70n,0xC76C51A3n,0xD192E819n,0xD6990624n,0xF40E3585n,0x106AA070n,0x19A4C116n,0x1E376C08n,0x2748774Cn,0x34B0BCB5n,0x391C0CB3n,0x4ED8AA4An,0x5B9CCA4Fn,0x682E6FF3n,0x748F82EEn,0x78A5636Fn,0x84C87814n,0x8CC70208n,0x90BEFFFAn,0xA4506CEBn,0xBEF9A3F7n,0xC67178F2n];
var CS64_COEFFICIENTS = [[0xE82E91B1n,0xB32700D0n],[0x44DE24C6n,0x88DFF51Dn],[0x3BEB65BCn,0x29514038n],[0xC89C5933n,0xB328CBDFn],[0x8D1EC211n,0xD405B4D5n],[0x314EF5D5n,0x26E55F3Cn],[0xE92491B1n,0x607801C6n],[0xF0A5B9D5n,0x82B2C1FBn],[0x6064CF3n,0xFA51A3DAn],[0xDA79FA60n,0x207CC464n],[0xBED20560n,0x3C3C74F3n],[0x89F9C9F8n,0xD2D14B61n],[0x35FA38C6n,0xBB04A2C1n],[0xCB49E3C6n,0xC5626167n]];
var CS64_FACTOR = 0x82893933n;
var CS64_ADJUSTMENT0 = 0xF2F90B1An;
var CS64_ADJUSTMENT1 = 0xB1A0000n;
var SIGMA0_ADJ = 0x59C0B80n;
var SIGMA1_ADJ = 0xB92C0n;
var SHA256_ADJ = 0xC9DC06A7n;

function rol16(v){v&=M;return ((v<<16n)|(v>>16n))&M;}
function sigma0(v){return ((v>>7n)^(v<<25n)^(v>>18n)^(v<<14n)^(v>>3n))&M;}
function sigma1(v){return ((v>>17n)^(v<<15n)^(v>>19n)^(v<<13n)^(v>>10n))&M;}
function sha256Rounds(state,words,firstRound){
  firstRound = firstRound||0;
  var a=state[0],b=state[1],c=state[2],d=state[3],e=state[4],f=state[5],g=state[6],h=state[7];
  var constants = firstRound===14 ? SHA256_BLOCK_CONSTANTS : SHA256_ROUND_CONSTANTS;
  var aligned = Math.min(64, Math.floor((firstRound+7)/8)*8);
  var i;
  for(i=firstRound;i<aligned;i++){
    var rotE=(e*0x100000001n), rotA=(a*0x100000001n);
    var t1=(h+((rotE>>6n)^(rotE>>11n)^(rotE>>25n))+(g^(e&(f^g)))+constants[i]+words[i])&M;
    var t2=(((rotA>>2n)^(rotA>>13n)^(rotA>>22n))+((a&b)|(c&(a|b))))&M;
    var oa=a,ob=b,oc=c,od=d,oe=e,of=f,og=g;
    a=(t1+t2)&M;b=oa;c=ob;d=oc;e=(od+t1)&M;f=oe;g=of;h=og;
  }
  for(i=aligned;i<64;i+=8){
    var rotE=(e*0x100000001n),rotA=(a*0x100000001n);
    var t1=(h+((rotE>>6n)^(rotE>>11n)^(rotE>>25n))+(g^(e&(f^g)))+constants[i]+words[i])&M;
    d=(d+t1)&M;
    h=(t1+((rotA>>2n)^(rotA>>13n)^(rotA>>22n))+((a&b)|(c&(a|b))))&M;
    rotE=(d*0x100000001n);rotA=(h*0x100000001n);
    t1=(g+((rotE>>6n)^(rotE>>11n)^(rotE>>25n))+(f^(d&(e^f)))+constants[i+1]+words[i+1])&M;
    c=(c+t1)&M;
    g=(t1+((rotA>>2n)^(rotA>>13n)^(rotA>>22n))+((h&a)|(b&(h|a))))&M;
    rotE=(c*0x100000001n);rotA=(g*0x100000001n);
    t1=(f+((rotE>>6n)^(rotE>>11n)^(rotE>>25n))+(e^(c&(d^e)))+constants[i+2]+words[i+2])&M;
    b=(b+t1)&M;
    f=(t1+((rotA>>2n)^(rotA>>13n)^(rotA>>22n))+((g&h)|(a&(g|h))))&M;
    rotE=(b*0x100000001n);rotA=(f*0x100000001n);
    t1=(e+((rotE>>6n)^(rotE>>11n)^(rotE>>25n))+(d^(b&(c^d)))+constants[i+3]+words[i+3])&M;
    a=(a+t1)&M;
    e=(t1+((rotA>>2n)^(rotA>>13n)^(rotA>>22n))+((f&g)|(h&(f|g))))&M;
    rotE=(a*0x100000001n);rotA=(e*0x100000001n);
    t1=(d+((rotE>>6n)^(rotE>>11n)^(rotE>>25n))+(c^(a&(b^c)))+constants[i+4]+words[i+4])&M;
    h=(h+t1)&M;
    d=(t1+((rotA>>2n)^(rotA>>13n)^(rotA>>22n))+((e&f)|(g&(e|f))))&M;
    rotE=(h*0x100000001n);rotA=(d*0x100000001n);
    t1=(c+((rotE>>6n)^(rotE>>11n)^(rotE>>25n))+(b^(h&(a^b)))+constants[i+5]+words[i+5])&M;
    g=(g+t1)&M;
    c=(t1+((rotA>>2n)^(rotA>>13n)^(rotA>>22n))+((d&e)|(f&(d|e))))&M;
    rotE=(g*0x100000001n);rotA=(c*0x100000001n);
    t1=(b+((rotE>>6n)^(rotE>>11n)^(rotE>>25n))+(a^(g&(h^a)))+constants[i+6]+words[i+6])&M;
    f=(f+t1)&M;
    b=(t1+((rotA>>2n)^(rotA>>13n)^(rotA>>22n))+((c&d)|(e&(c|d))))&M;
    rotE=(f*0x100000001n);rotA=(b*0x100000001n);
    t1=(a+((rotE>>6n)^(rotE>>11n)^(rotE>>25n))+(h^(f&(g^h)))+constants[i+7]+words[i+7])&M;
    e=(e+t1)&M;
    a=(t1+((rotA>>2n)^(rotA>>13n)^(rotA>>22n))+((b&c)|(d&(b|c))))&M;
  }
  return [a,b,c,d,e,f,g,h];
}
function expandSchedule(words,firstWord){
  firstWord = firstWord||16;
  for(var i=firstWord;i<64;i++){
    var x=words[i-2],y=words[i-15];
    var s1=(x>>17n)^(x<<15n)^(x>>19n)^(x<<13n)^(x>>10n);
    var s0=(y>>7n)^(y<<25n)^(y>>18n)^(y<<14n)^(y>>3n);
    words.push((s1+words[i-7]+s0+words[i-16])&M);
  }
}
function sha256Init(data){
  var words=new Array(14).fill(0n);
  words.push((BigInt(data[0])<<16n)|(BigInt(data[1])<<8n)|BigInt(data[2]));
  words.push((BigInt(data[3])<<24n)|(BigInt(data[4])<<16n)|(BigInt(data[5])<<8n)|BigInt(data[6]));
  for(var i=16;i<30;i++){
    var v=SHA256_SCHEDULE[i-16];
    if(i-2>=14) v += (i===16 ? (sigma1(words[i-2])^SIGMA1_ADJ) : sigma1(words[i-2]));
    if(i-7>=14) v += words[i-7];
    if(i-15>=14) v += (i===29 ? (sigma0(words[i-15])^SIGMA0_ADJ) : sigma0(words[i-15]));
    words.push(v&M);
  }
  words.push((sigma1(words[28])+words[23]+sigma0(words[15])+words[14]+SHA256_ADJ-SHA256_ROUND_CONSTANTS[14])&M);
  expandSchedule(words,31);
  var working=sha256Rounds(SHA256_STATE,words,14);
  return SHA256_INITIAL.map((v,i)=>(v+working[i])&M);
}
function sha256Digest(data){
  var length=57+data.length;
  var padded=data.slice(7);
  padded.push(0x80);
  var zeros=(55-length)%64; if(zeros<0) zeros+=64;
  for(var z=0;z<zeros;z++) padded.push(0);
  var bitLen=BigInt(length*8);
  padded.push(Number((bitLen>>56n)&0xFFn),Number((bitLen>>48n)&0xFFn),Number((bitLen>>40n)&0xFFn),Number((bitLen>>32n)&0xFFn),
              Number((bitLen>>24n)&0xFFn),Number((bitLen>>16n)&0xFFn),Number((bitLen>>8n)&0xFFn),Number(bitLen&0xFFn));
  var state=sha256Init(data.slice(0,7));
  for(var off=0;off<padded.length;off+=64){
    var words=[];
    for(var k=0;k<16;k++) words.push((BigInt(padded[off+k*4])<<24n)|(BigInt(padded[off+k*4+1])<<16n)|(BigInt(padded[off+k*4+2])<<8n)|BigInt(padded[off+k*4+3]));
    expandSchedule(words,16);
    var working=sha256Rounds(state,words,0);
    state=state.map((v,i)=>(v+working[i])&M);
  }
  var hex="";
  for(var q=0;q<8;q++) hex+=state[q].toString(16).padStart(8,"0");
  return hex.toUpperCase();
}
function wordsLe4Even(data){
  var padded=[0].concat(data);
  while(padded.length%4!==0) padded.push(0);
  var words=[];
  for(var i=0;i<padded.length;i+=4) words.push(BigInt(padded[i])|(BigInt(padded[i+1])<<8n)|(BigInt(padded[i+2])<<16n)|(BigInt(padded[i+3])<<24n));
  if(words.length%2) words.push(0n);
  return words;
}
function cs64Digest(data,digestBytes){
  var keyA=(BigInt(digestBytes[0])|(BigInt(digestBytes[1])<<8n)|(BigInt(digestBytes[2])<<16n)|(BigInt(digestBytes[3])<<24n))|1n;
  var keyB=(BigInt(digestBytes[4])|(BigInt(digestBytes[5])<<8n)|(BigInt(digestBytes[6])<<16n)|(BigInt(digestBytes[7])<<24n))|1n;
  var factors=[(keyA*CS64_FACTOR)&M,(keyB*CS64_FACTOR)&M];
  var terms=[],offsets=[];
  for(var i=0;i<CS64_COEFFICIENTS.length;i++){
    var c=CS64_COEFFICIENTS[i];
    terms.push((c[0]*factors[i%2])&M);
    offsets.push(c[1]);
  }
  var words=wordsLe4Even(data);
  for(var j=0;j<words.length;j++){
    var word=words[j], kf=(j%2===0?keyA:keyB);
    var term=(word*kf)&M;
    var off=(rol16(word)*(j%2===0?0xEF0569FBn:0xC31713DBn))&M;
    if(j===0){ term=(term+CS64_ADJUSTMENT0*factors[0])&M; off=(off+CS64_ADJUSTMENT1)&M; }
    terms.push(term); offsets.push(off);
  }
  var swapAcc=0n,swapLast=0n,state=0n,acc=0n;
  for(var idx=0;idx<terms.length;idx+=2){
    var x=terms[idx],y=terms[idx+1];
    var t=rol16((offsets[idx]+x)&M);
    var q=(t*0x76F50F34n)&M;
    swapAcc=(swapAcc+(((rol16(q)*0xC3EFEA97n)+q)&M))&M;
    t=rol16((offsets[idx+1]+y)&M);
    q=(t*0x1881CE3Cn)&M;
    swapLast=(((rol16(q)*0x35BD1EC9n)+q)&M);
    swapAcc=(swapAcc+swapLast)&M;
    state=(state*keyA+x)&M;
    state=rol16(state)*0xCF98B111n&M;
    state=rol16(state)*0x87085B9Fn&M;
    state=rol16(state)*0x12CEB96Dn&M;
    state=rol16(state)*0x257E1D83n&M;
    acc=(acc+state)&M;
    t=(state*keyB+y)&M;
    t=rol16(t)*0xA27416F5n&M;
    t=rol16(t)*0xD38396FFn&M;
    state=(rol16(rol16(t)*0x7C932B89n&M)*0xBFA49F69n)&M;
    acc=(acc+state)&M;
  }
  return [(swapLast^state)&M,(swapAcc^acc)&M];
}
function generateSecMsGec(unixTimestamp){
  var ticks = (unixTimestamp===undefined ? Date.now()/1000 : unixTimestamp) + WIN_EPOCH;
  ticks -= ticks % 300;
  ticks *= 10000000;
  var str = ticks.toFixed(0)+TOKEN;
  var bytes=[]; for(var i=0;i<str.length;i++) bytes.push(str.charCodeAt(i));
  var hex=sha256Digest(bytes);
  var digestBytes=[]; for(var k=0;k<8;k++) digestBytes.push(parseInt(hex.substr(k*2,2),16));
  var cs=cs64Digest(bytes,digestBytes);
  function leHex(w){return w.toString(16).padStart(8,"0").match(/../g).reverse().join("");}
  return (leHex(cs[0])+leHex(cs[1])).toUpperCase()+"-"+hex;
}
