// 現行Web版のロジックをそのままモジュール化したもの。
// パーサ・集計・時代区分・制覇率・名寄せ・リトライ・IndexedDB/localStorageキーは現行と同一。
let started=false;
export function initLegacy(){
  if(started) return window.__ml;
  started=true;


/*CORE_START*/
function pad2(n){return String(n).padStart(2,"0")}
function dateKeyOf(d){return d.getFullYear()+"-"+pad2(d.getMonth()+1)+"-"+pad2(d.getDate())}
function monthKeyOf(d){return d.getFullYear()+"-"+pad2(d.getMonth()+1)}
function createBuilder(){
  return {trackMap:new Map(),artistMap:new Map(),tracks:[],artists:[],months:{},days:{},reasons:{},
    total:0,skippedEntries:0,firstTs:Infinity,lastTs:-Infinity};
}
function addEntry(b,e){
  if(!e||!e.ts)return false;
  var name=e.master_metadata_track_name, artist=e.master_metadata_album_artist_name;
  if(!name||!artist)return false;
  var d=new Date(e.ts); var ts=d.getTime();
  if(!isFinite(ts))return false;
  var ms=Math.max(0,Number(e.ms_played)||0);
  var key=name+"\u0001"+artist;
  var ti=b.trackMap.get(key);
  if(ti===undefined){
    ti=b.tracks.length; b.trackMap.set(key,ti);
    b.tracks.push({t:name,a:artist,al:e.master_metadata_album_album_name||"",n:0,ms:0,maxMs:0,first:ts,last:ts,sk:0,skMs:0,shN:0,shSk:0,reasons:{}});
  }
  var tr=b.tracks[ti];
  var ai=b.artistMap.get(artist);
  if(ai===undefined){
    ai=b.artists.length; b.artistMap.set(artist,ai);
    b.artists.push({name:artist,n:0,ms:0,first:ts,last:ts,months:{}});
  }
  var ar=b.artists[ai];
  var skipped=e.skipped===true||e.reason_end==="fwdbtn";
  tr.n++; tr.ms+=ms; if(ms>tr.maxMs)tr.maxMs=ms; if(!tr.al&&e.master_metadata_album_album_name)tr.al=e.master_metadata_album_album_name; if(ts<tr.first)tr.first=ts; if(ts>tr.last)tr.last=ts;
  if(skipped){tr.sk++; tr.skMs+=ms;}
  if(e.shuffle===true){tr.shN++; if(skipped)tr.shSk++;}
  if(e.reason_end){tr.reasons[e.reason_end]=(tr.reasons[e.reason_end]||0)+1;
    b.reasons[e.reason_end]=(b.reasons[e.reason_end]||0)+1;}
  ar.n++; ar.ms+=ms; if(ts<ar.first)ar.first=ts; if(ts>ar.last)ar.last=ts;
  var mk=monthKeyOf(d);
  ar.months[mk]=(ar.months[mk]||0)+ms;
  var mo=b.months[mk]||(b.months[mk]={ms:0,n:0,by:{}});
  mo.ms+=ms; mo.n++; mo.by[ai]=(mo.by[ai]||0)+ms;
  var dk=dateKeyOf(d);
  var day=b.days[dk]||(b.days[dk]=[]);
  day.push([d.getHours()*60+d.getMinutes(),ti,ms,skipped?1:0]);
  b.total++; if(ts<b.firstTs)b.firstTs=ts; if(ts>b.lastTs)b.lastTs=ts;
  return true;
}
function finalizeBuilder(b,source){
  Object.keys(b.days).forEach(function(k){b.days[k].sort(function(x,y){return x[0]-y[0]})});
  return {v:1,source:source||"",importedAt:Date.now(),total:b.total,
    firstTs:b.firstTs===Infinity?0:b.firstTs,lastTs:b.lastTs===-Infinity?0:b.lastTs,
    tracks:b.tracks,artists:b.artists,months:b.months,days:b.days,reasons:b.reasons};
}
function monthList(agg){return Object.keys(agg.months).sort()}
function dominantOfMonth(agg,mk){
  var by=agg.months[mk].by,best=-1,bestMs=-1;
  Object.keys(by).forEach(function(k){if(by[k]>bestMs){bestMs=by[k];best=Number(k)}});
  return best;
}
function computeEras(agg){
  var months=monthList(agg),eras=[];
  months.forEach(function(mk){
    var dom=dominantOfMonth(agg,mk);
    var last=eras[eras.length-1];
    if(last&&last.artistIdx===dom&&last.endMonth===prevMonth(mk)){
      last.endMonth=mk; last.months.push(mk); last.ms+=agg.months[mk].ms; last.n+=agg.months[mk].n;
    }else{
      eras.push({artistIdx:dom,artist:agg.artists[dom].name,startMonth:mk,endMonth:mk,
        months:[mk],ms:agg.months[mk].ms,n:agg.months[mk].n});
    }
  });
  // 1か月だけの時代は前後の長い方へ吸収して、帯のノイズを減らす
  var merged=true;
  while(merged&&eras.length>2){
    merged=false;
    for(var i=0;i<eras.length;i++){
      if(eras[i].months.length===1){
        var prev=eras[i-1],next=eras[i+1];
        var target=(prev&&next)?(prev.months.length>=next.months.length?prev:next):(prev||next);
        if(target){
          target.months=target.months.concat(eras[i].months).sort();
          target.startMonth=target.months[0]; target.endMonth=target.months[target.months.length-1];
          target.ms+=eras[i].ms; target.n+=eras[i].n;
          eras.splice(i,1); merged=true; break;
        }
      }
    }
  }
  eras.forEach(function(er){
    er.name=er.artist+"の時代";
    er.hours=er.ms/3600000;
  });
  return eras;
}
function prevMonth(mk){
  var y=Number(mk.slice(0,4)),m=Number(mk.slice(5,7))-1;
  if(m===0){y--;m=12}
  return y+"-"+pad2(m);
}
function buriedTracks(agg,opts){
  opts=opts||{};
  var minPlays=opts.minPlays||8, gapDays=opts.gapDays||365, limit=opts.limit||30;
  var ref=agg.lastTs, out=[];
  agg.tracks.forEach(function(tr){
    var gap=(ref-tr.last)/86400000;
    if(tr.n>=minPlays&&gap>=gapDays){
      out.push({t:tr.t,a:tr.a,n:tr.n,ms:tr.ms,first:tr.first,last:tr.last,gapDays:Math.floor(gap)});
    }
  });
  out.sort(function(x,y){return y.n-x.n||y.ms-x.ms});
  return out.slice(0,limit);
}
function comebackArtists(agg,opts){
  opts=opts||{};
  var minGap=opts.minGapMonths||6, out=[];
  var months=monthList(agg);
  if(!months.length)return out;
  agg.artists.forEach(function(ar){
    var active=Object.keys(ar.months).filter(function(mk){return ar.months[mk]>0}).sort();
    if(active.length<2)return;
    var best=null;
    for(var i=1;i<active.length;i++){
      var gap=monthDiff(active[i-1],active[i])-1;
      if(gap>=minGap){
        var beforeMs=0,afterMs=0;
        active.forEach(function(mk){if(mk<active[i])beforeMs+=ar.months[mk];else afterMs+=ar.months[mk]});
        if(beforeMs>=3600000&&afterMs>=1800000){
          if(!best||gap>best.gapMonths)best={artist:ar.name,gapMonths:gap,
            lastBefore:active[i-1],returned:active[i],beforeHours:beforeMs/3600000,afterHours:afterMs/3600000,
            first:ar.first,last:ar.last,n:ar.n};
        }
      }
    }
    if(best)out.push(best);
  });
  out.sort(function(x,y){return y.beforeHours-x.beforeHours});
  return out.slice(0,opts.limit||20);
}
function monthDiff(a,b){
  return (Number(b.slice(0,4))-Number(a.slice(0,4)))*12+(Number(b.slice(5,7))-Number(a.slice(5,7)));
}
function skipStats(agg,opts){
  opts=opts||{};
  var minPlays=opts.minPlays||10, rows=[];
  agg.tracks.forEach(function(tr){
    if(tr.n<minPlays)return;
    var rate=tr.sk/tr.n;
    rows.push({t:tr.t,a:tr.a,n:tr.n,sk:tr.sk,rate:rate,
      avgSkipSec:tr.sk?tr.skMs/tr.sk/1000:null,
      shuffleRate:tr.shN>=5?tr.shSk/tr.shN:null,
      nonShuffleRate:(tr.n-tr.shN)>=5?(tr.sk-tr.shSk)/(tr.n-tr.shN):null,
      reasons:tr.reasons});
  });
  var byRate=rows.slice().sort(function(x,y){return y.rate-x.rate||y.n-x.n}).slice(0,15);
  var lovedButSkipped=rows.filter(function(r){return r.rate>=0.35})
    .sort(function(x,y){return y.n-x.n}).slice(0,15);
  var introCut=rows.filter(function(r){return r.avgSkipSec!==null&&r.avgSkipSec<=15&&r.rate>=0.3})
    .sort(function(x,y){return y.rate-x.rate}).slice(0,15);
  var shuffleOnly=rows.filter(function(r){
      return r.shuffleRate!==null&&r.nonShuffleRate!==null&&r.shuffleRate-r.nonShuffleRate>=0.3;})
    .sort(function(x,y){return (y.shuffleRate-y.nonShuffleRate)-(x.shuffleRate-x.nonShuffleRate)}).slice(0,15);
  var totalReasons=Object.keys(agg.reasons).reduce(function(s,k){return s+agg.reasons[k]},0);
  var reasonRows=Object.keys(agg.reasons).map(function(k){
    return {reason:k,n:agg.reasons[k],pct:totalReasons?agg.reasons[k]/totalReasons*100:0};
  }).sort(function(x,y){return y.n-x.n});
  return {byRate:byRate,lovedButSkipped:lovedButSkipped,introCut:introCut,shuffleOnly:shuffleOnly,reasonRows:reasonRows};
}
function anniversaries(agg,today,windowDays){
  today=today||new Date(); windowDays=windowDays==null?7:windowDays;
  var out=[];
  agg.tracks.forEach(function(tr){
    var f=new Date(tr.first);
    var years=today.getFullYear()-f.getFullYear();
    if(years<1)return;
    var thisYear=new Date(today.getFullYear(),f.getMonth(),f.getDate());
    var diffDays=Math.round((stripDay(thisYear)-stripDay(today))/86400000);
    if(Math.abs(diffDays)<=windowDays){
      out.push({t:tr.t,a:tr.a,n:tr.n,first:tr.first,years:years,diffDays:diffDays});
    }
  });
  out.sort(function(x,y){return Math.abs(x.diffDays)-Math.abs(y.diffDays)||y.n-x.n});
  return out;
}
function stripDay(d){return new Date(d.getFullYear(),d.getMonth(),d.getDate()).getTime()}
function daySummary(agg,dk){
  var plays=(agg.days[dk]||[]).map(function(p){
    var tr=agg.tracks[p[1]];
    return {minute:p[0],t:tr.t,a:tr.a,ms:p[2],skipped:p[3]===1};
  });
  var totalMs=plays.reduce(function(s,p){return s+p.ms},0);
  var byArtist={};
  plays.forEach(function(p){byArtist[p.a]=(byArtist[p.a]||0)+p.ms});
  var topArtist=null,topMs=-1;
  Object.keys(byArtist).forEach(function(k){if(byArtist[k]>topMs){topMs=byArtist[k];topArtist=k}});
  var longest=plays.slice().sort(function(x,y){return y.ms-x.ms})[0]||null;
  return {date:dk,plays:plays,totalMs:totalMs,topArtist:topArtist,longest:longest};
}

function inRange(dk,from,to){return dk>=from&&dk<=to}
function periodStats(agg,from,to){
  var trackMap={},artistMap={},albumMap={},months={},hours=new Array(24).fill(0),
      weekdays=new Array(7).fill(0),total=0,totalMs=0;
  Object.keys(agg.days).forEach(function(dk){
    if(!inRange(dk,from,to))return;
    var wd=new Date(dk+"T12:00:00").getDay();
    agg.days[dk].forEach(function(p){
      var tr=agg.tracks[p[1]],ms=p[2];
      total++;totalMs+=ms;
      var t=trackMap[p[1]]||(trackMap[p[1]]={idx:p[1],t:tr.t,a:tr.a,al:tr.al||"",n:0,ms:0,sk:0});
      t.n++;t.ms+=ms;if(p[3])t.sk++;
      var ar=artistMap[tr.a]||(artistMap[tr.a]={name:tr.a,n:0,ms:0,sk:0});
      ar.n++;ar.ms+=ms;if(p[3])ar.sk++;
      if(tr.al){
        var alb=albumMap[tr.al+"\u0001"+tr.a]||(albumMap[tr.al+"\u0001"+tr.a]={album:tr.al,a:tr.a,n:0,ms:0});
        alb.n++;alb.ms+=ms;
      }
      var mk=dk.slice(0,7);months[mk]=(months[mk]||0)+ms;
      hours[Math.floor(p[0]/60)%24]+=ms;weekdays[wd]+=ms;
    });
  });
  function sorted(map){return Object.keys(map).map(function(k){return map[k]})
    .sort(function(x,y){return y.ms-x.ms||y.n-x.n})}
  return {from:from,to:to,total:total,totalMs:totalMs,tracks:sorted(trackMap),
    artists:sorted(artistMap),albums:sorted(albumMap),months:months,hours:hours,weekdays:weekdays};
}
function artistStats(agg,name,from,to){
  var trackMap={},albumMap={},months={},hours=new Array(24).fill(0),total=0,totalMs=0,sk=0,firstDay=null,lastDay=null;
  Object.keys(agg.days).sort().forEach(function(dk){
    if(!inRange(dk,from,to))return;
    agg.days[dk].forEach(function(p){
      var tr=agg.tracks[p[1]];if(tr.a!==name)return;
      var ms=p[2];total++;totalMs+=ms;if(p[3])sk++;
      if(!firstDay)firstDay=dk;lastDay=dk;
      var t=trackMap[p[1]]||(trackMap[p[1]]={idx:p[1],t:tr.t,a:tr.a,al:tr.al||"",n:0,ms:0,sk:0});
      t.n++;t.ms+=ms;if(p[3])t.sk++;
      if(tr.al){var alb=albumMap[tr.al]||(albumMap[tr.al]={album:tr.al,a:name,n:0,ms:0});alb.n++;alb.ms+=ms}
      var mk=dk.slice(0,7);months[mk]=(months[mk]||0)+ms;
      hours[Math.floor(p[0]/60)%24]+=ms;
    });
  });
  function sorted(map){return Object.keys(map).map(function(k){return map[k]})
    .sort(function(x,y){return y.ms-x.ms||y.n-x.n})}
  var overall=null;
  agg.artists.forEach(function(a){if(a.name===name)overall=a});
  return {name:name,total:total,totalMs:totalMs,sk:sk,firstDay:firstDay,lastDay:lastDay,
    tracks:sorted(trackMap),albums:sorted(albumMap),months:months,hours:hours,overall:overall};
}
function trackStats(agg,idx,from,to){
  var months={},hours=new Array(24).fill(0),total=0,totalMs=0,sk=0,firstDay=null,lastDay=null;
  Object.keys(agg.days).sort().forEach(function(dk){
    if(!inRange(dk,from,to))return;
    agg.days[dk].forEach(function(p){
      if(p[1]!==idx)return;
      total++;totalMs+=p[2];if(p[3])sk++;
      if(!firstDay)firstDay=dk;lastDay=dk;
      var mk=dk.slice(0,7);months[mk]=(months[mk]||0)+p[2];
      hours[Math.floor(p[0]/60)%24]+=p[2];
    });
  });
  return {idx:idx,track:agg.tracks[idx]||null,total:total,totalMs:totalMs,sk:sk,
    firstDay:firstDay,lastDay:lastDay,months:months,hours:hours};
}
function itunesRetryDelay(status,attempt){
  if((status===403||status===429)&&attempt<3)return [10000,20000,40000][attempt];
  return null;
}
/*CORE_END*/



var agg=null;
var $=function(id){return document.getElementById(id)};
function esc(s){return String(s==null?"":s).replace(/[&<>"']/g,function(c){return{"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]})}
function fmtDate(ts){var d=new Date(ts);return d.getFullYear()+"年"+(d.getMonth()+1)+"月"+d.getDate()+"日"}
function fmtMonth(mk){return mk.slice(0,4)+"年"+Number(mk.slice(5,7))+"月"}
function fmtHours(ms){var h=ms/3600000;return h>=100?Math.round(h).toLocaleString()+"時間":h.toFixed(1)+"時間"}
function fmtDur(ms){var s=Math.round(ms/1000);if(s<60)return s+"秒";var m=Math.floor(s/60);return m+"分"+pad2(s%60)+"秒"}
function setStatus(t){$("status").textContent=t}

/* ---------- IndexedDB ---------- */
function idb(){return new Promise(function(res,rej){
  var r=indexedDB.open("temporary-archaeology",1);
  r.onupgradeneeded=function(){r.result.createObjectStore("kv")};
  r.onsuccess=function(){res(r.result)}; r.onerror=function(){rej(r.error)};
})}
function idbSet(v){return idb().then(function(db){return new Promise(function(res,rej){
  var tx=db.transaction("kv","readwrite");tx.objectStore("kv").put(v,"agg");
  tx.oncomplete=res;tx.onerror=function(){rej(tx.error)};})})}
function idbGet(){return idb().then(function(db){return new Promise(function(res,rej){
  var rq=db.transaction("kv").objectStore("kv").get("agg");
  rq.onsuccess=function(){res(rq.result||null)};rq.onerror=function(){rej(rq.error)};})})}
function idbClear(){return idb().then(function(db){return new Promise(function(res,rej){
  var tx=db.transaction("kv","readwrite");tx.objectStore("kv").delete("agg");
  tx.oncomplete=res;tx.onerror=function(){rej(tx.error)};})})}

/* ---------- ストリーミングJSONパーサ ----------
   トップレベル配列の要素オブジェクトを1つずつ切り出して処理する。
   ファイル全体を文字列化しないので、大きな履歴でもメモリが膨らまない。 */
async function streamJsonEntries(readable,onBatch){
  var reader=readable.getReader(),dec=new TextDecoder();
  var buf="",scanPos=0,depth=0,inStr=false,escNext=false,objStart=-1,count=0,batch=[];
  function scan(text){
    buf+=text;
    while(scanPos<buf.length){
      var c=buf[scanPos];
      if(objStart<0){
        if(c==="{"){objStart=scanPos;depth=1;inStr=false;escNext=false}
        scanPos++; continue;
      }
      if(inStr){
        if(escNext)escNext=false;
        else if(c==="\\")escNext=true;
        else if(c==='"')inStr=false;
      }else{
        if(c==='"')inStr=true;
        else if(c==="{"||c==="[")depth++;
        else if(c==="}"||c==="]"){
          depth--;
          if(depth===0){
            var raw=buf.slice(objStart,scanPos+1);
            try{batch.push(JSON.parse(raw));count++}catch(e){}
            buf=buf.slice(scanPos+1); objStart=-1; scanPos=0; continue;
          }
        }
      }
      scanPos++;
    }
    if(objStart>0){buf=buf.slice(objStart);scanPos-=objStart;objStart=0}
    else if(objStart<0){buf="";scanPos=0}
  }
  while(true){
    var r=await reader.read();
    if(r.done)break;
    scan(dec.decode(r.value,{stream:true}));
    if(batch.length>=2000){await onBatch(batch,count);batch=[]}
  }
  scan(dec.decode());
  if(batch.length)await onBatch(batch,count);
  return count;
}

/* ---------- ZIPパーサ(自前) ---------- */
async function zipEntries(file){
  var tailSize=Math.min(file.size,65557+22);
  var tail=new Uint8Array(await file.slice(file.size-tailSize).arrayBuffer());
  var dv=new DataView(tail.buffer,tail.byteOffset,tail.byteLength);
  var eocd=-1;
  for(var i=tail.length-22;i>=0;i--){if(dv.getUint32(i,true)===0x06054b50){eocd=i;break}}
  if(eocd<0)throw new Error("ZIPとして読めませんでした");
  var cdCount=dv.getUint16(eocd+10,true);
  var cdSize=dv.getUint32(eocd+12,true);
  var cdOff=dv.getUint32(eocd+16,true);
  if(cdOff===0xffffffff||cdSize===0xffffffff)throw new Error("ZIP64形式には未対応です。JSONを直接選んでください");
  var cd=new Uint8Array(await file.slice(cdOff,cdOff+cdSize).arrayBuffer());
  var cdv=new DataView(cd.buffer,cd.byteOffset,cd.byteLength);
  var entries=[],pos=0,dec=new TextDecoder();
  for(var n=0;n<cdCount&&pos+46<=cd.length;n++){
    if(cdv.getUint32(pos,true)!==0x02014b50)break;
    var method=cdv.getUint16(pos+10,true);
    var compSize=cdv.getUint32(pos+20,true);
    var nameLen=cdv.getUint16(pos+28,true);
    var extraLen=cdv.getUint16(pos+30,true);
    var commentLen=cdv.getUint16(pos+32,true);
    var localOff=cdv.getUint32(pos+42,true);
    var name=dec.decode(cd.slice(pos+46,pos+46+nameLen));
    entries.push({name:name,method:method,compSize:compSize,localOff:localOff});
    pos+=46+nameLen+extraLen+commentLen;
  }
  return entries;
}
async function zipEntryStream(file,entry){
  var head=new Uint8Array(await file.slice(entry.localOff,entry.localOff+30).arrayBuffer());
  var dv=new DataView(head.buffer,head.byteOffset,head.byteLength);
  if(dv.getUint32(0,true)!==0x04034b50)throw new Error("ZIPの内部構造が壊れています: "+entry.name);
  var nameLen=dv.getUint16(26,true),extraLen=dv.getUint16(28,true);
  var dataStart=entry.localOff+30+nameLen+extraLen;
  var blob=file.slice(dataStart,dataStart+entry.compSize);
  if(entry.method===0)return blob.stream();
  if(entry.method===8){
    if(typeof DecompressionStream==="undefined")
      throw new Error("このブラウザはZIP展開(DecompressionStream)に対応していません。JSONを直接選んでください");
    return blob.stream().pipeThrough(new DecompressionStream("deflate-raw"));
  }
  throw new Error("未対応の圧縮方式です: "+entry.name);
}

async function importFiles(files){
  var builder=createBuilder(),processed=0,fileCount=0;
  $("progress").style.display="block";
  var bar=$("progress").firstElementChild;
  async function handleStream(stream,label){
    fileCount++;
    await streamJsonEntries(stream,async function(batch,count){
      for(var i=0;i<batch.length;i++)if(addEntry(builder,batch[i]))processed++;
      setStatus(label+" を読み込み中… "+processed.toLocaleString()+"件");
      bar.style.width=Math.min(95,processed/1500)+"%";
      await new Promise(function(r){setTimeout(r,0)});
    });
  }
  try{
    for(var f=0;f<files.length;f++){
      var file=files[f];
      if(/\.zip$/i.test(file.name)){
        var entries=await zipEntries(file);
        var targets=entries.filter(function(e){return /Streaming_History_Audio.*\.json$/i.test(e.name)});
        if(!targets.length)targets=entries.filter(function(e){return /\.json$/i.test(e.name)&&!/video/i.test(e.name)});
        if(!targets.length)throw new Error(file.name+" の中に再生履歴JSONが見つかりませんでした");
        targets.sort(function(a,b){return a.name<b.name?-1:1});
        for(var t=0;t<targets.length;t++){
          setStatus(targets[t].name.split("/").pop()+" を読み込み中…");
          await handleStream(await zipEntryStream(file,targets[t]),targets[t].name.split("/").pop());
        }
      }else if(/\.json$/i.test(file.name)){
        await handleStream(file.stream(),file.name);
      }else{
        throw new Error("対応していないファイルです: "+file.name);
      }
    }
    if(!builder.total)throw new Error("再生履歴として読める記録がありませんでした。Extended Streaming History のファイルか確認してください");
    agg=finalizeBuilder(builder,files.map(function(x){return x.name}).join(", "));
    bar.style.width="100%";
    setStatus(processed.toLocaleString()+"件を読み込みました。");
    try{await idbSet(agg)}catch(e){setStatus(processed.toLocaleString()+"件を読み込みました。保存に失敗したため、次回は再読み込みが必要です。")}
    renderAll();
  }catch(err){
    setStatus("読み込みに失敗しました: "+err.message);
  }finally{
    setTimeout(function(){$("progress").style.display="none";bar.style.width="0"},600);
  }
}




var ERA_COLORS=["#c73e1d","#2e5e4e","#8a6d1f","#40506b","#7a3b4f","#4f6b2e","#6b4a2f","#33555e","#8c4a2f","#54486b"];
function artistColor(idx){return ERA_COLORS[idx%ERA_COLORS.length]}

function renderMeta(){
  var el=$("metaStats");
  if(!agg){el.hidden=true;return}
  el.hidden=false;
  var totalMs=agg.tracks.reduce(function(s,t){return s+t.ms},0);
  el.innerHTML=
    "<div><b>"+agg.total.toLocaleString()+"件</b><span>再生記録</span></div>"+
    "<div><b>"+fmtDate(agg.firstTs)+" 〜 "+fmtDate(agg.lastTs)+"</b><span>履歴の期間</span></div>"+
    "<div><b>"+agg.tracks.length.toLocaleString()+"曲</b><span>聴いた曲</span></div>"+
    "<div><b>"+agg.artists.length.toLocaleString()+"組</b><span>アーティスト</span></div>"+
    "<div><b>"+fmtHours(totalMs)+"</b><span>総再生時間</span></div>";
  $("clearBtn").hidden=false;
}

function renderDay(dk){
  var out=$("dayOut");
  if(!agg){out.innerHTML='<p class="empty">データタブで履歴を読み込んでください。</p>';return}
  var s=daySummary(agg,dk);
  var d=new Date(dk+"T12:00:00");
  var head="<h3>"+d.getFullYear()+"年"+(d.getMonth()+1)+"月"+d.getDate()+"日</h3>";
  if(!s.plays.length){
    out.innerHTML=head+'<p class="empty">この日の再生記録はありません。</p>';return;
  }
  var html=head+"<p class=\"sub\">"+s.plays.length+"件・合計"+fmtDur(s.totalMs)+
    (s.topArtist?"・最も長く聴いたのは "+esc(s.topArtist):"")+
    (s.longest?"・その日の一曲は「"+esc(s.longest.t)+"」（"+esc(s.longest.a)+"、"+fmtDur(s.longest.ms)+"）":"")+"</p>";
  html+='<ol class="plays">';
  s.plays.forEach(function(p){
    html+="<li><time>"+pad2(Math.floor(p.minute/60))+":"+pad2(p.minute%60)+"</time>"+
      '<span><span class="t">'+esc(p.t)+'</span>'+(p.skipped?'<span class="skipmark">スキップ</span>':"")+
      '<br><span class="a">'+esc(p.a)+"</span></span>"+
      '<span class="d">'+fmtDur(p.ms)+"</span></li>";
  });
  html+="</ol>";
  out.innerHTML=html;
}

function renderEras(){
  var out=$("eraOut");
  if(!agg){return}
  var months=monthList(agg),eras=computeEras(agg);
  if(!months.length){out.innerHTML='<p class="empty">データが不足しています。</p>';return}
  var W=832,H=108,padL=8,padR=8,bandY=6,bandH=28,baseY=88;
  var bw=(W-padL-padR)/months.length;
  var maxMs=Math.max.apply(null,months.map(function(mk){return agg.months[mk].ms}));
  var svg='<svg viewBox="0 0 '+W+" "+H+'" width="100%" role="img" aria-label="月ごとの最多再生アーティストの帯と月間再生時間の棒グラフ">';
  // 棒グラフの目盛り線（最大・半分）と軸
  [1,0.5].forEach(function(f){
    var gy=baseY-28*f;
    svg+='<line x1="'+padL+'" y1="'+gy+'" x2="'+(W-padR)+'" y2="'+gy+'" stroke="var(--line)" stroke-width="1"/>';
    svg+='<text x="'+(W-padR)+'" y="'+(gy-4)+'" text-anchor="end">'+fmtHours(maxMs*f)+"</text>";
  });
  months.forEach(function(mk,i){
    var dom=dominantOfMonth(agg,mk);
    var x=padL+i*bw;
    svg+='<rect x="'+x.toFixed(1)+'" y="'+bandY+'" width="'+Math.max(1,bw-0.5).toFixed(1)+'" height="'+bandH+'" rx="2" fill="'+artistColor(dom)+'"><title>'+fmtMonth(mk)+" 最多: "+esc(agg.artists[dom].name)+"</title></rect>";
    var bh=(agg.months[mk].ms/maxMs)*28;
    svg+='<rect x="'+x.toFixed(1)+'" y="'+(baseY-bh).toFixed(1)+'" width="'+Math.max(1,bw-0.5).toFixed(1)+'" height="'+bh.toFixed(1)+'" fill="'+(agg.months[mk].ms===maxMs?"var(--accent)":"var(--muted)")+'" opacity="'+(agg.months[mk].ms===maxMs?"1":"0.55")+'"><title>'+fmtMonth(mk)+" "+fmtHours(agg.months[mk].ms)+"</title></rect>";
    if(mk.slice(5,7)==="01"||i===0)
      svg+='<text x="'+x.toFixed(1)+'" y="'+(baseY+14)+'">'+mk.slice(0,4)+"年</text>";
  });
  svg+='<line x1="'+padL+'" y1="'+baseY+'" x2="'+(W-padR)+'" y2="'+baseY+'" stroke="var(--muted)" stroke-width="1" opacity="0.6"/>';
  svg+="</svg>";
  var seen={},legend="";
  eras.forEach(function(er,ei){
    if(seen[er.artistIdx])return; seen[er.artistIdx]=1;
    legend+='<button type="button" data-era="'+ei+'" aria-label="'+esc(er.artist)+'の時代へ移動"><i style="background:'+artistColor(er.artistIdx)+'"></i>'+esc(er.artist)+"</button>";
  });
  var html=svg+'<div class="legend">'+legend+"</div>";
  eras.forEach(function(er,ei){
    html+='<div class="era" id="era-'+ei+'"><span class="when">'+fmtMonth(er.startMonth)+" 〜 "+fmtMonth(er.endMonth)+
      "（"+er.months.length+"か月）</span> <span class=\"dot\" style=\"background:"+artistColor(er.artistIdx)+'\"></span><b>'+esc(er.name)+"</b>"+
      '<span class="note">　'+fmtHours(er.ms)+"・"+er.n.toLocaleString()+"件</span></div>";
  });
  out.innerHTML=html;
  out.querySelectorAll("[data-era]").forEach(function(btn){
    btn.addEventListener("click",function(){
      var el=$("era-"+btn.getAttribute("data-era"));
      if(!el)return;
      el.scrollIntoView({behavior:window.matchMedia("(prefers-reduced-motion: reduce)").matches?"auto":"smooth",block:"start"});
      el.classList.add("flash");
      setTimeout(function(){el.classList.remove("flash")},1600);
    });
  });
}

function trackTable(rows,cols){
  var html="<table><thead><tr>"+cols.map(function(c){return '<th class="'+(c.num?"num":"")+'">'+c.label+"</th>"}).join("")+"</tr></thead><tbody>";
  rows.forEach(function(r){
    html+="<tr>"+cols.map(function(c){return '<td class="'+(c.num?"num":"")+'">'+c.cell(r)+"</td>"}).join("")+"</tr>";
  });
  return html+"</tbody></table>";
}
function nameCell(r){return "<b>"+esc(r.t)+"</b><br><span class=\"note\">"+esc(r.a)+"</span>"}

function renderBuried(){
  var out=$("buriedOut"); if(!agg)return;
  var rows=buriedTracks(agg,{});
  if(!rows.length){out.innerHTML='<p class="empty">条件に合う曲はありません。</p>';return}
  out.innerHTML=trackTable(rows,[
    {label:"曲",cell:nameCell},
    {label:"再生回数",num:true,cell:function(r){return r.n.toLocaleString()+"回"}},
    {label:"最後に聴いた日",num:true,cell:function(r){return fmtDate(r.last)}},
    {label:"空白",num:true,cell:function(r){return Math.floor(r.gapDays/30)+"か月"}}
  ]);
}

function renderComeback(){
  var out=$("comebackOut"); if(!agg)return;
  var rows=comebackArtists(agg,{});
  if(!rows.length){out.innerHTML='<p class="empty">条件に合うアーティストはありません。</p>';return}
  var html="";
  rows.forEach(function(r){
    html+='<div class="era"><b>'+esc(r.artist)+"</b>"+
      '<span class="note">　'+fmtMonth(r.lastBefore)+"まで聴いていて、"+r.gapMonths+"か月の空白のあと "+
      fmtMonth(r.returned)+"に復帰。空白前 "+r.beforeHours.toFixed(1)+"時間 → 復帰後 "+r.afterHours.toFixed(1)+"時間</span></div>";
  });
  out.innerHTML=html;
}

function renderSkip(){
  var out=$("skipOut"); if(!agg)return;
  var s=skipStats(agg,{});
  var html="<h3>終わり方の内訳</h3>";
  if(s.reasonRows.length){
    html+=trackTable(s.reasonRows.slice(0,8),[
      {label:"reason_end",cell:function(r){return esc(reasonLabel(r.reason))}},
      {label:"件数",num:true,cell:function(r){return r.n.toLocaleString()+"件"}},
      {label:"割合",num:true,cell:function(r){return r.pct.toFixed(1)+"%"}},
      {label:"",cell:function(r){return '<span class="bar" style="display:block"><i style="width:'+r.pct.toFixed(1)+'%"></i></span>'}}
    ]);
  }
  function skipTable(title,rows,extra){
    if(!rows.length)return "<h3>"+title+'</h3><p class="empty">条件に合う曲はありません。</p>';
    return "<h3>"+title+"</h3>"+trackTable(rows,[
      {label:"曲",cell:nameCell},
      {label:"再生",num:true,cell:function(r){return r.n+"回"}},
      {label:"スキップ率",num:true,cell:function(r){return Math.round(r.rate*100)+"%"}},
      {label:"飛ばすまで平均",num:true,cell:function(r){return r.avgSkipSec==null?"—":Math.round(r.avgSkipSec)+"秒"}},
      {label:extra.label,num:true,cell:extra.cell}
    ]);
  }
  html+=skipTable("よく飛ばすのに、よく再生する曲",s.lovedButSkipped,
    {label:"スキップ回数",cell:function(r){return r.sk+"回"}});
  html+=skipTable("イントロで切られる曲（平均15秒以内・スキップ率30%以上）",s.introCut,
    {label:"スキップ回数",cell:function(r){return r.sk+"回"}});
  html+=skipTable("シャッフルのときだけ飛ばされる曲",s.shuffleOnly,
    {label:"シャッフル時 / 通常",cell:function(r){
      return Math.round(r.shuffleRate*100)+"% / "+Math.round(r.nonShuffleRate*100)+"%"}});
  html+=skipTable("スキップ率が高い曲（10回以上再生）",s.byRate,
    {label:"スキップ回数",cell:function(r){return r.sk+"回"}});
  out.innerHTML=html;
}
function reasonLabel(r){
  return {trackdone:"最後まで再生",fwdbtn:"次へボタン",backbtn:"戻るボタン",
    clickrow:"別の曲を選択",playbtn:"再生ボタン",remote:"リモート操作",
    trackerror:"再生エラー",endplay:"再生終了",logout:"ログアウト",unexpected_exit:"予期しない終了"}[r]||r;
}

function renderAnniv(){
  var out=$("annivOut"); if(!agg)return;
  var rows=anniversaries(agg,new Date(),7);
  if(!rows.length){out.innerHTML='<p class="empty">今日から7日以内の記念日はありません。</p>';return}
  out.innerHTML=trackTable(rows,[
    {label:"曲",cell:nameCell},
    {label:"初聴取",num:true,cell:function(r){return fmtDate(r.first)}},
    {label:"記念日",num:true,cell:function(r){
      return r.diffDays===0?"今日で"+r.years+"年":(r.diffDays>0?r.diffDays+"日後に"+r.years+"年":(-r.diffDays)+"日前に"+r.years+"年")}},
    {label:"再生回数",num:true,cell:function(r){return r.n+"回"}}
  ]);
}


function renderToday(){
  var out=$("todayOut");
  if(!agg){out.innerHTML="";return}
  var today=new Date();
  var doy=Math.floor((stripDay(today)-stripDay(new Date(today.getFullYear(),0,0)))/86400000);
  var cands=[];
  var anniv=anniversaries(agg,today,0)[0];
  if(anniv)cands.push({kind:"初聴取記念日",main:"「"+anniv.t+"」",
    sub:anniv.a+"・今日で"+anniv.years+"年・"+anniv.n+"回再生",href:"#anniv",label:"記念日を見る"});
  var buried=buriedTracks(agg,{limit:20});
  if(buried.length){var b=buried[doy%buried.length];
    cands.push({kind:"埋もれた名曲",main:"「"+b.t+"」",
      sub:b.a+"・"+b.n+"回聴いて、最後は"+fmtDate(b.last),href:"#buried",label:"発掘リストを見る"});}
  var y1dk=dateKeyOf(new Date(today.getFullYear()-1,today.getMonth(),today.getDate()));
  var y1=daySummary(agg,y1dk);
  if(y1.plays.length&&y1.longest)cands.push({kind:"1年前の今日",main:"「"+y1.longest.t+"」",
    sub:y1.longest.a+"・その日は"+y1.plays.length+"件、合計"+fmtDur(y1.totalMs),href:"#day",label:"あの日を見る"});
  var comebacks=comebackArtists(agg,{});
  if(comebacks.length){var c=comebacks[doy%comebacks.length];
    cands.push({kind:"離脱と復帰",main:c.artist,
      sub:c.gapMonths+"か月の空白のあと、"+fmtMonth(c.returned)+"に復帰",href:"#comeback",label:"復帰の記録を見る"});}
  if(!cands.length){out.innerHTML="";return}
  var pick=cands[doy%cands.length];
  out.innerHTML='<div class="today"><p class="kind">今日の掘り起こし — '+esc(pick.kind)+'</p>'+
    '<p class="main">'+esc(pick.main)+'</p><p class="sub2">'+esc(pick.sub)+'</p>'+
    '<div class="row"><a href="'+pick.href+'"><button type="button">'+esc(pick.label)+"</button></a></div></div>";
}

function renderAll(){
  renderMeta(); renderToday(); renderEras(); renderBuried(); renderComeback(); renderSkip(); renderAnniv();
  if(typeof renderStatsTab==="function")renderStatsTab();
  if(typeof syncListenedFromAgg==="function"){syncListenedFromAgg();renderDiscoAll();}
  var today=new Date();
  var dk=dateKeyOf(new Date(today.getFullYear()-1,today.getMonth(),today.getDate()));
  $("dateInput").value=dk;
  renderDay(dk);
}




/* ---------- デモデータ ---------- */
function demoAgg(){
  var seed=20261212;
  function rnd(){seed=(seed*1103515245+12345)%2147483648;return seed/2147483648}
  var b=createBuilder(),now=new Date();
  var eras=[
    {artist:"青葉市子ふうの誰か",tracks:["朝のうた","川辺","ひかりの粒","冬支度"],months:14,weight:0.55},
    {artist:"夜更かしバンド",tracks:["終電前","蛍光灯","雨宿り","信号待ち"],months:12,weight:0.6},
    {artist:"海辺の合唱団",tracks:["潮騒","水平線","貝殻","夏の終わり"],months:12,weight:0.55}
  ];
  var others=[["駅前シンガー","改札"],["山の上のピアノ","稜線"],["真夜中ラジオ","周波数"],["図書室のうた","栞"]];
  var start=new Date(now.getFullYear(),now.getMonth()-37,1);
  for(var m=0;m<38;m++){
    var era=m<14?eras[0]:(m<26?eras[1]:eras[2]);
    var daysInMonth=new Date(start.getFullYear(),start.getMonth()+m+1,0).getDate();
    for(var day=1;day<=daysInMonth;day++){
      var plays=4+Math.floor(rnd()*10);
      for(var i=0;i<plays;i++){
        var useEra=rnd()<era.weight;
        var artist,track;
        if(useEra){artist=era.artist;track=era.tracks[Math.floor(rnd()*era.tracks.length)]}
        else{var o=others[Math.floor(rnd()*others.length)];artist=o[0];track=o[1]}
        var d=new Date(start.getFullYear(),start.getMonth()+m,day,7+Math.floor(rnd()*16),Math.floor(rnd()*60));
        if(d>now)continue;
        var skipped=rnd()<(track==="蛍光灯"?0.55:0.12);
        addEntry(b,{ts:d.toISOString(),ms_played:skipped?Math.floor(5000+rnd()*20000):Math.floor(150000+rnd()*120000),
          master_metadata_track_name:track,master_metadata_album_artist_name:artist,master_metadata_album_album_name:artist+"のアルバム",
          skipped:skipped,reason_end:skipped?"fwdbtn":"trackdone",shuffle:rnd()<0.4,platform:"demo"});
      }
    }
  }
  // 記念日: ちょうど2年前の今日に初聴取した曲
  var annivDate=new Date(now.getFullYear()-2,now.getMonth(),now.getDate(),20,15);
  for(var k=0;k<24;k++){
    var dd=new Date(annivDate.getTime()+k*86400000*17);
    if(dd>now)break;
    addEntry(b,{ts:dd.toISOString(),ms_played:210000,master_metadata_track_name:"記念日の曲",
      master_metadata_album_artist_name:"海辺の合唱団",skipped:false,reason_end:"trackdone",shuffle:false,platform:"demo"});
  }
  return finalizeBuilder(b,"デモデータ");
}

/* ---------- 共有カード ---------- */
function makeCard(){
  if(!agg){$("cardStatus").textContent="先に履歴を読み込んでください。";return}
  var today=new Date();
  var anniv=anniversaries(agg,today,0)[0];
  var buried=buriedTracks(agg,{limit:1})[0];
  var y1=daySummary(agg,dateKeyOf(new Date(today.getFullYear()-1,today.getMonth(),today.getDate())));
  var cv=document.createElement("canvas");cv.width=1080;cv.height=1350;
  var ctx=cv.getContext("2d");
  ctx.fillStyle="#faf8f4";ctx.fillRect(0,0,1080,1350);
  ctx.save();ctx.beginPath();ctx.rect(0,0,1080,1350);ctx.clip();
  ctx.fillStyle="rgba(199,62,29,.08)";
  ctx.beginPath();ctx.arc(920,120,340,0,Math.PI*2);ctx.fill();
  ctx.fillStyle="rgba(214,164,65,.10)";
  ctx.beginPath();ctx.arc(60,1240,300,0,Math.PI*2);ctx.fill();
  ctx.restore();
  ctx.strokeStyle="rgba(28,26,23,.14)";ctx.lineWidth=2;
  ctx.strokeRect(36,36,1008,1278);
  ctx.fillStyle="#1c1a17";ctx.textBaseline="top";
  ctx.font="600 44px -apple-system,'Hiragino Sans',sans-serif";
  ctx.fillText("Spotify統計",72,72);
  ctx.fillStyle="#6f6a61";ctx.font="32px -apple-system,'Hiragino Sans',sans-serif";
  ctx.fillText(today.getFullYear()+"年"+(today.getMonth()+1)+"月"+today.getDate()+"日の掘り起こし",72,140);
  ctx.strokeStyle="#c73e1d";ctx.lineWidth=6;
  ctx.beginPath();ctx.moveTo(72,216);ctx.lineTo(180,216);ctx.stroke();
  var y=280;
  function block(label,main,sub){
    ctx.fillStyle="#c73e1d";ctx.font="600 30px -apple-system,'Hiragino Sans',sans-serif";
    ctx.fillText(label,72,y);y+=52;
    ctx.fillStyle="#1c1a17";ctx.font="600 52px -apple-system,'Hiragino Sans',sans-serif";
    wrapText(ctx,main,72,y,936,64).forEach(function(){y+=64});
    ctx.fillStyle="#6f6a61";ctx.font="34px -apple-system,'Hiragino Sans',sans-serif";
    wrapText(ctx,sub,72,y+4,936,46).forEach(function(){y+=46});
    y+=40;
    ctx.strokeStyle="rgba(28,26,23,.10)";ctx.lineWidth=2;
    ctx.beginPath();ctx.moveTo(72,y);ctx.lineTo(1008,y);ctx.stroke();
    y+=48;
  }
  if(anniv)block("初聴取記念日","「"+anniv.t+"」",anniv.a+"・今日で"+anniv.years+"年・"+anniv.n+"回再生");
  if(buried)block("埋もれた名曲","「"+buried.t+"」",buried.a+"・"+buried.n+"回聴いて、最後は"+fmtDate(buried.last));
  if(y1.plays.length)block("1年前の今日",y1.plays.length+"件・"+fmtDur(y1.totalMs),
    y1.longest?("その日の一曲は「"+y1.longest.t+"」（"+y1.longest.a+"）"):"");
  if(!anniv&&!buried&&!y1.plays.length)block("今日の掘り起こし","静かな一日でした","履歴の期間: "+fmtDate(agg.firstTs)+" 〜 "+fmtDate(agg.lastTs));
  ctx.strokeStyle="#c73e1d";ctx.lineWidth=6;
  ctx.beginPath();ctx.moveTo(72,1204);ctx.lineTo(180,1204);ctx.stroke();
  ctx.fillStyle="#6f6a61";ctx.font="28px -apple-system,'Hiragino Sans',sans-serif";
  ctx.fillText("再生履歴 "+agg.total.toLocaleString()+"件から",72,1232);
  cv.toBlob(function(blob){
    var url=URL.createObjectURL(blob);
    $("cardOut").innerHTML='<p><img alt="共有カード" style="max-width:100%;border-radius:28px;box-shadow:0 12px 32px rgb(60 45 25/.14)" src="'+url+'"></p>'+
      '<p><a href="'+url+'" download="spotify-stats-card.png"><button type="button" class="primary">PNGを保存</button></a></p>';
    $("cardStatus").textContent="カードを作りました。";
  },"image/png");
}
function wrapText(ctx,text,x,y,maxW,lineH){
  var lines=[],line="";
  String(text).split("").forEach(function(ch){
    if(ctx.measureText(line+ch).width>maxW&&line){lines.push(line);line=ch}
    else line+=ch;
  });
  if(line)lines.push(line);
  lines.forEach(function(l,i){ctx.fillText(l,x,y+i*lineH)});
  return lines;
}

/* ---------- 操作 ---------- */
$("pickBtn").addEventListener("click",function(){$("fileInput").click()});
$("fileInput").addEventListener("change",function(e){
  if(e.target.files.length)importFiles(Array.prototype.slice.call(e.target.files));
  e.target.value="";
});
var drop=$("drop");
["dragenter","dragover"].forEach(function(ev){drop.addEventListener(ev,function(e){e.preventDefault();drop.classList.add("over")})});
["dragleave","drop"].forEach(function(ev){drop.addEventListener(ev,function(e){e.preventDefault();drop.classList.remove("over")})});
drop.addEventListener("drop",function(e){
  var files=Array.prototype.slice.call(e.dataTransfer.files);
  if(files.length)importFiles(files);
});
$("demoBtn").addEventListener("click",async function(){
  agg=demoAgg();
  setStatus("デモデータ（"+agg.total.toLocaleString()+"件）");
  try{await idbSet(agg)}catch(e){}
  renderAll();
});
$("clearBtn").addEventListener("click",async function(){
  await idbClear();agg=null;renderMeta();$("todayOut").innerHTML="";
  var empties={dayOut:"データタブで履歴を読み込んでください。",
    eraOut:"データタブで履歴を読み込んでください。",
    buriedOut:"データタブで履歴を読み込んでください。",
    comebackOut:"データタブで履歴を読み込んでください。",
    skipOut:"データタブで履歴を読み込んでください。",
    annivOut:"データタブで履歴を読み込んでください。"};
  Object.keys(empties).forEach(function(id){
    $(id).innerHTML='<p class="empty">'+empties[id]+"</p>"});
  $("clearBtn").hidden=true;
  if(typeof renderStatsTab==="function")renderStatsTab();
  setStatus("保存した集計を消しました。");
});
$("dateInput").addEventListener("change",function(e){if(e.target.value)renderDay(e.target.value)});
function jumpYearsAgo(n){
  var t=new Date();
  var dk=dateKeyOf(new Date(t.getFullYear()-n,t.getMonth(),t.getDate()));
  $("dateInput").value=dk;renderDay(dk);
}
$("y1Btn").addEventListener("click",function(){jumpYearsAgo(1)});
$("y3Btn").addEventListener("click",function(){jumpYearsAgo(3)});
$("randBtn").addEventListener("click",function(){
  if(!agg){setStatus("先に履歴を読み込んでください。");return}
  var keys=Object.keys(agg.days).filter(function(k){return agg.days[k].length>=5});
  if(!keys.length)keys=Object.keys(agg.days);
  var dk=keys[Math.floor(Math.random()*keys.length)];
  $("dateInput").value=dk;renderDay(dk);
});
$("cardBtn").addEventListener("click",makeCard);

(async function restore(){
  try{
    var saved=await idbGet();
    if(saved&&saved.v===1&&saved.total){
      agg=saved;
      setStatus("保存済みの集計（"+agg.total.toLocaleString()+"件）");
      renderAll();
    }
  }catch(e){}
})();



/* ---------- タブ ---------- */
function showTab(name){
  ["stats","arch","disco","data"].forEach(function(t){
    $("panel-"+t).hidden = t!==name;
  });
  if(window.__mlOnTab) window.__mlOnTab(name);
  window.scrollTo(0,0);
}

function goData(){ showTab("data"); }

/* ---------- 統計 ---------- */
var periodMode="all", periodYear="", periodCustom=null, selectedArtist="", lastPeriod=null;
function periodRange(){
  if(!agg) return null;
  if(periodCustom) return {from:periodCustom.from,to:periodCustom.to,
    label:periodCustom.from.replace(/-/g,"/")+" 〜 "+periodCustom.to.replace(/-/g,"/")};
  var last=new Date(agg.lastTs);
  if(periodYear){
    return {from:periodYear+"-01-01", to:periodYear+"-12-31", label:periodYear+"年"};
  }
  if(periodMode==="all") return {from:"0000-01-01", to:"9999-12-31", label:"全期間"};
  var days = periodMode==="year"?365:(periodMode==="half"?182:30);
  var from=new Date(last.getTime()-days*86400000);
  return {from:dateKeyOf(from), to:dateKeyOf(last),
    label:periodMode==="year"?"直近1年":(periodMode==="half"?"直近6か月":"直近30日")};
}
function periodAgg(){
  var r=periodRange(); if(!r) return null;
  var p=periodStats(agg,r.from,r.to); p.label=r.label;
  p.allArtists=p.artists; p.allTracks=p.tracks;
  p.tracks=p.tracks.slice(0,30); p.artists=p.artists.slice(0,30); p.albums=p.albums.slice(0,30);
  lastPeriod=p; return p;
}
function barChart(items,maxMs,labelFn){
  var W=832,H=108,padL=8,padR=8,baseY=88;
  if(!items.length) return "";
  var bw=(W-padL-padR)/items.length;
  var svg='<svg viewBox="0 0 '+W+" "+H+'" width="100%" role="img">';
  [1,0.5].forEach(function(f){
    var gy=baseY-56*f;
    svg+='<line x1="'+padL+'" y1="'+gy+'" x2="'+(W-padR)+'" y2="'+gy+'" stroke="var(--line)" stroke-width="1"/>';
    svg+='<text x="'+(W-padR)+'" y="'+(gy-4)+'" text-anchor="end">'+fmtHours(maxMs*f)+"</text>";
  });
  items.forEach(function(it,i){
    var bh=maxMs?56*it.ms/maxMs:0, x=padL+i*bw;
    svg+='<rect x="'+x.toFixed(1)+'" y="'+(baseY-bh).toFixed(1)+'" width="'+Math.max(1,bw-2).toFixed(1)+
      '" height="'+bh.toFixed(1)+'" rx="2" fill="'+(it.ms===maxMs?"var(--accent)":"var(--muted)")+
      '" opacity="'+(it.ms===maxMs?"1":"0.55")+'"><title>'+esc(it.label)+" "+fmtHours(it.ms)+"</title></rect>";
    var lab=labelFn(it,i);
    if(lab) svg+='<text x="'+(x+bw/2).toFixed(1)+'" y="'+(baseY+14)+'" text-anchor="middle">'+esc(lab)+"</text>";
  });
  svg+='<line x1="'+padL+'" y1="'+baseY+'" x2="'+(W-padR)+'" y2="'+baseY+'" stroke="var(--muted)" stroke-width="1" opacity="0.6"/></svg>';
  return svg;
}
function rankTable(title,rows,nameFn){
  if(!rows.length) return "<h3>"+title+'</h3><p class="empty">この期間の再生はありません。</p>';
  var maxMs=rows[0].ms;
  return "<h3>"+title+"</h3>"+trackTable(rows,[
    {label:"名前",cell:nameFn},
    {label:"再生時間",num:true,cell:function(r){return fmtHours(r.ms)}},
    {label:"回数",num:true,cell:function(r){return r.n.toLocaleString()+"回"}},
    {label:"",cell:function(r,i){return '<span class="rankbar" style="display:block"><i class="'+(r.ms===maxMs?"top":"")+'" style="width:'+(maxMs?Math.round(r.ms/maxMs*100):0)+'%"></i></span>'}}
  ]);
}
function renderStatsTab(){
  var out=$("statsOut");
  var yearSel=$("yearSel");
  if(agg){
    var years={};
    Object.keys(agg.months).forEach(function(mk){years[mk.slice(0,4)]=1});
    var cur=yearSel.value;
    yearSel.innerHTML='<option value="">年を選ぶ</option>'+Object.keys(years).sort().reverse()
      .map(function(y){return '<option value="'+y+'">'+y+"年</option>"}).join("");
    yearSel.value=cur;
  }
  if(!agg){
    $("summaryOut").innerHTML="";
    $("artistListOut").innerHTML="";$("detailOut").innerHTML="";
    out.innerHTML='<p class="empty">データタブで履歴を読み込んでください。</p>'+
      '<div class="row" style="margin-top:16px"><button type="button" class="primary" onclick="goData()">データタブで履歴を読み込む</button></div>';
    return;
  }
  var firstDk=dateKeyOf(new Date(agg.firstTs)),lastDk=dateKeyOf(new Date(agg.lastTs));
  ["customFrom","customTo"].forEach(function(id){var el=$(id);el.min=firstDk;el.max=lastDk;
    if(!el.value)el.value=id==="customFrom"?firstDk:lastDk;});
  var p=periodAgg();
  var monthItems=Object.keys(p.months).sort().map(function(mk){return {label:fmtMonth(mk),ms:p.months[mk],mk:mk}});
  var monthMax=monthItems.reduce(function(s,x){return Math.max(s,x.ms)},0);
  var hourItems=p.hours.map(function(ms,h){return {label:h+"時",ms:ms,h:h}});
  var hourMax=Math.max.apply(null,p.hours.concat([0]));
  var wdNames=["日","月","火","水","木","金","土"];
  var wdItems=p.weekdays.map(function(ms,i){return {label:wdNames[i]+"曜",ms:ms}});
  var wdMax=Math.max.apply(null,p.weekdays.concat([0]));
  $("summaryOut").innerHTML=
    '<div class="summary"><div class="summary-main"><b>'+fmtHours(p.totalMs)+'</b><span>'+esc(p.label)+"の総再生時間</span></div>"+
    '<div class="summary-side"><span>'+p.total.toLocaleString()+"件</span>"+
    (p.artists.length?'<span>最多 '+esc(p.artists[0].name)+"</span>":"")+
    (p.tracks.length?'<span>一曲 '+esc(p.tracks[0].t)+"</span>":"")+"</div></div>";
  out.innerHTML=
    rankTable("曲ランキング（曲名を選ぶと詳細）",p.tracks,function(r){return '<button type="button" class="linkbtn" data-track="'+r.idx+'">'+nameCell(r)+"</button>"})+
    rankTable("アーティストランキング（名前を選ぶと詳細）",p.artists,function(r){return '<button type="button" class="linkbtn" data-artist="'+encodeURIComponent(r.name)+'"><b>'+esc(r.name)+"</b></button>"})+
    rankTable("アルバムランキング",p.albums,function(r){return '<button type="button" class="linkbtn" data-artist="'+encodeURIComponent(r.a)+'"><b>'+esc(r.album)+'</b><br><span class="note">'+esc(r.a)+"</span></button>"})+
    "<h3>月別再生時間</h3>"+barChart(monthItems,monthMax,function(it){
      return it.mk.slice(5,7)==="01"?it.mk.slice(0,4)+"年":""})+
    "<h3>時間帯別再生時間</h3>"+barChart(hourItems,hourMax,function(it){
      return it.h%3===0?it.h+"時":""})+
    "<h3>曜日別再生時間</h3>"+barChart(wdItems,wdMax,function(it){return it.label});
  renderArtistList();
  if(selectedArtist) renderArtistDetail(selectedArtist,false);
}

function monthChart(months){
  var items=Object.keys(months).sort().map(function(mk){return {label:fmtMonth(mk),ms:months[mk],mk:mk}});
  var mx=items.reduce(function(s,x){return Math.max(s,x.ms)},0);
  return items.length?barChart(items,mx,function(it){return it.mk.slice(5,7)==="01"?it.mk.slice(0,4)+"年":""}):'<p class="empty">この期間の再生はありません。</p>';
}
function hourChart(hours){
  var items=hours.map(function(ms,h){return {label:h+"時",ms:ms,h:h}});
  var mx=Math.max.apply(null,hours.concat([0]));
  return barChart(items,mx,function(it){return it.h%3===0?it.h+"時":""});
}
function topHour(hours){var b=0;hours.forEach(function(ms,h){if(ms>hours[b])b=h});return hours[b]?b+"時台":"—"}
function renderArtistList(){
  var out=$("artistListOut"); if(!agg||!lastPeriod){out.innerHTML="";return}
  var q=$("artistSearch").value.trim().toLowerCase();
  var rows=lastPeriod.allArtists.filter(function(r){return !q||r.name.toLowerCase().indexOf(q)>=0}).slice(0,50);
  if(!rows.length){out.innerHTML='<p class="empty">該当なし。検索語か期間を変えてください。</p>';return}
  out.innerHTML='<ul class="artistlist">'+rows.map(function(r){
    return '<li><button type="button" data-artist="'+encodeURIComponent(r.name)+'"><span><b>'+esc(r.name)+'</b></span><span class="note">'+fmtHours(r.ms)+'・'+r.n.toLocaleString()+'回</span></button></li>';
  }).join("")+"</ul>"+(lastPeriod.allArtists.length>rows.length&&!q?'<p class="note">上位50組。検索で絞り込み可。</p>':"");
}
function renderArtistDetail(name,scroll){
  selectedArtist=name;
  var r=periodRange(); if(!r)return;
  var d=artistStats(agg,name,r.from,r.to),out=$("detailOut");
  var overall=d.overall?("全期間では"+fmtDate(d.overall.first)+"から"+fmtDate(d.overall.last)+"まで、"+fmtHours(d.overall.ms)+"・"+d.overall.n.toLocaleString()+"回。"):"";
  out.innerHTML='<div class="detailbox"><div class="row" style="justify-content:space-between"><h3 style="margin:0">'+esc(name)+'</h3><button type="button" id="detailClose">詳細を閉じる</button></div>'+
    '<p class="sub">'+esc(r.label)+'：'+fmtHours(d.totalMs)+'・'+d.total.toLocaleString()+'回'+
    (d.total?"・スキップ率"+Math.round(d.sk/d.total*100)+"%":"")+
    (d.firstDay?"・この期間の最初は"+d.firstDay.replace(/-/g,"/")+"、最後は"+d.lastDay.replace(/-/g,"/"):"")+
    '・よく聴く時間帯は'+topHour(d.hours)+'。'+overall+'</p>'+
    (d.total?rankTable("曲ランキング",d.tracks.slice(0,30),function(x){return '<button type="button" class="linkbtn" data-track="'+x.idx+'">'+nameCell(x)+"</button>"})+
    rankTable("アルバム",d.albums.slice(0,30),function(x){return "<b>"+esc(x.album)+"</b>"})+
    "<h3>月別再生時間</h3>"+monthChart(d.months)+
    "<h3>時間帯別再生時間</h3>"+hourChart(d.hours)
    :'<p class="empty">この期間の再生はありません。期間を広げてください。</p>')+"</div>";
  $("detailClose").addEventListener("click",function(){selectedArtist="";out.innerHTML=""});
  if(scroll!==false)out.scrollIntoView({behavior:"smooth",block:"start"});
}
function renderTrackDetail(idx){
  var r=periodRange(); if(!r)return;
  var d=trackStats(agg,idx,r.from,r.to),out=$("detailOut"); if(!d.track)return;
  var tr=d.track;
  out.innerHTML='<div class="detailbox"><div class="row" style="justify-content:space-between"><h3 style="margin:0">'+esc(tr.t)+'</h3><button type="button" id="detailClose">詳細を閉じる</button></div>'+
   '<p class="sub"><button type="button" class="linkbtn" style="width:auto" data-artist="'+encodeURIComponent(tr.a)+'">'+esc(tr.a)+'</button>'+
   (tr.al?"・"+esc(tr.al):"")+'</p>'+
   '<p class="sub">'+esc(r.label)+'：'+fmtHours(d.totalMs)+'・'+d.total.toLocaleString()+'回'+
   (d.total?"・スキップ率"+Math.round(d.sk/d.total*100)+"%":"")+
   (d.firstDay?"・この期間の最初は"+d.firstDay.replace(/-/g,"/")+"、最後は"+d.lastDay.replace(/-/g,"/"):"")+
   '・よく聴く時間帯は'+topHour(d.hours)+'。全期間では'+fmtDate(tr.first)+'から'+fmtDate(tr.last)+'まで、'+fmtHours(tr.ms)+'・'+tr.n.toLocaleString()+'回。</p>'+
   (d.total?"<h3>月別再生時間</h3>"+monthChart(d.months)+"<h3>時間帯別再生時間</h3>"+hourChart(d.hours)
   :'<p class="empty">この期間の再生はありません。期間を広げてください。</p>')+"</div>";
  $("detailClose").addEventListener("click",function(){out.innerHTML=""});
  out.scrollIntoView({behavior:"smooth",block:"start"});
}
$("panel-stats").addEventListener("click",function(e){
  var ab=e.target.closest("[data-artist]"),tb=e.target.closest("[data-track]");
  if(tb){renderTrackDetail(Number(tb.dataset.track));return}
  if(ab)renderArtistDetail(decodeURIComponent(ab.dataset.artist));
});
$("artistSearch").addEventListener("input",renderArtistList);
$("customApply").addEventListener("click",function(){
  var from=$("customFrom").value,to=$("customTo").value;
  if(!from||!to){$("periodStatus").textContent="開始日と終了日の両方を選んでください。";return}
  if(from>to){var t=from;from=to;to=t;$("customFrom").value=from;$("customTo").value=to}
  periodCustom={from:from,to:to};periodYear="";$("yearSel").value="";
  $("periodSeg").querySelectorAll("button").forEach(function(x){x.setAttribute("aria-pressed","false")});
  $("customClear").hidden=false;$("periodStatus").textContent="";
  renderStatsTab();
});
$("customClear").addEventListener("click",function(){
  periodCustom=null;$("customClear").hidden=true;periodMode="all";
  $("periodSeg").querySelectorAll("button").forEach(function(x){x.setAttribute("aria-pressed",String(x.dataset.period==="all"))});
  renderStatsTab();
});
$("periodSeg").querySelectorAll("button").forEach(function(b){
  b.addEventListener("click",function(){
    periodMode=b.dataset.period; periodYear=""; periodCustom=null; $("customClear").hidden=true; $("yearSel").value="";
    $("periodSeg").querySelectorAll("button").forEach(function(x){
      x.setAttribute("aria-pressed",String(x===b))});
    renderStatsTab();
  });
});
renderStatsTab();
$("yearSel").addEventListener("change",function(e){
  periodYear=e.target.value;
  if(periodYear){periodCustom=null;$("customClear").hidden=true;
    $("periodSeg").querySelectorAll("button").forEach(function(x){
      x.setAttribute("aria-pressed","false")});
  }
  renderStatsTab();
});



/* ---------- 制覇率（Temporary6から移植、聴いた曲は共有集計から導出） ---------- */
const VERSION_WORDS = [
"remaster","remastered","live","acoustic","instrumental","karaoke","off vocal",
"remix","demo","tv size","tv-size","short ver","short version","edit","mix",
"version","ver.","piano","strings","orchestra","unplugged","session",
"カラオケ","オフボーカル","インスト","ライブ","アコースティック","リマスター","デモ"
];
function stripFeat(s){
s = s.replace(/[\(\[\uFF08\u3010][^\)\]\uFF09\u3011]*\b(?:feat\.?|featuring|ft\.?)\b[^\)\]\uFF09\u3011]*[\)\]\uFF09\u3011]/gi, " ");
s = s.replace(/\s+(?:feat\.?|featuring|ft\.?)\s+.+$/i, " ");
s = s.replace(/[\(\[\uFF08\u3010][^\)\]\uFF09\u3011]*\bwith\b[^\)\]\uFF09\u3011]*[\)\]\uFF09\u3011]/gi, " ");
return s;
}
function stripVersion(s){
s = s.replace(/[\(\[\uFF08\u3010]([^\)\]\uFF09\u3011]*)[\)\]\uFF09\u3011]/g, (m, inner) => {
const low = inner.toLowerCase();
return VERSION_WORDS.some(w => low.includes(w)) || /^\s*\d{4}\s*$/.test(inner)? " ": m;
});
s = s.replace(/\s+-\s+[^-]+$/g, (m) => {
const low = m.toLowerCase();
return VERSION_WORDS.some(w => low.includes(w))? "": m;
});
return s;
}
function normalizeTitle(title, merge){
let s = String(title == null? "": title).normalize("NFKC").toLowerCase();
s = stripFeat(s);
if (merge) s = stripVersion(s);
s = s.replace(/[^\p{L}\p{N}]+/gu, "");
return s;
}
function normalizeArtist(name){
return String(name == null? "": name).normalize("NFKC").toLowerCase()
.replace(/[^\p{L}\p{N}]+/gu, "");
}
function computeRate(catalog, listened, merge, thresholdMs){
const seen = new Map();
for (const item of catalog || []){
const key = normalizeTitle(item.t, merge);
if (!key || seen.has(key)) continue;
seen.set(key, item);
}
const heard = [], unheard = [];
for (const [key, item] of seen){
const rec = listened? listened.get(key): undefined;
if (rec && rec.maxMs >= thresholdMs) heard.push({...item, plays: rec.plays});
else unheard.push(item);
}
const total = seen.size;
return { total, heardCount: heard.length, unheardCount: unheard.length,
rate: total? heard.length / total: null, heard, unheard};
}
function albumRates(catalog, listened, merge, thresholdMs){
const byAlbum = new Map();
for (const item of catalog || []){
const alb = item.a || "（アルバム不明）";
if (!byAlbum.has(alb)) byAlbum.set(alb, []);
byAlbum.get(alb).push(item);
}
const rows = [];
for (const [album, items] of byAlbum){
const r = computeRate(items, listened, merge, thresholdMs);
rows.push({ album, year: items[0].y || "", total: r.total,
heard: r.heardCount, rate: r.rate});
}
rows.sort((x, y) => String(x.year).localeCompare(String(y.year)) || x.album.localeCompare(y.album, "ja"));
return rows;
}
function sortTracks(items, mode){
const list = (items || []).slice();
const by = (x,y) => String(x||"").localeCompare(String(y||""), "ja");
if (mode === "album") list.sort((x,y) => by(x.a,y.a) || by(x.t,y.t));
else if (mode === "year") list.sort((x,y) => by(x.y,y.y) || by(x.a,y.a) || by(x.t,y.t));
else if (mode === "title") list.sort((x,y) => by(x.t,y.t));
return list;
}

const DEFAULT_ARTISTS = [
["9Lana",[]],["Ado",[]],["back number",[]],["DECO*27",["DECO27"]],
["Kanaria",[]],["King Gnu",[]],["大森元貴",["Motoki Ohmori","大森 元貴"]],
["Mrs. GREEN APPLE",[]],["なとり",["natori"]],["siip",[]],["RADWIMPS",[]],
["Official髭男dism",["Official HIGE DANdism","Official髭男Dism"]],
["nqrse",[]],["SEKAI NO OWARI",[]],["syudou",[]],["Vaundy",[]],
["ずっと真夜中でいいのに。",["ZUTOMAYO","ずっと真夜中でいいのに"]],
["ヨルシカ",["Yorushika"]],["ロクデナシ",["Rokudenashi"]],
["内緒のピアス",[]],["米津玄師",["Kenshi Yonezu"]]
];
const LS_KEY = "temporary-lab.discography.v1";
const d$ = id => document.getElementById("disco-" + id);
let discoState = loadDisco() || {
artists: DEFAULT_ARTISTS.map(([name, aliases]) =>
({ name, aliases, artistId: null, artistName: "", catalog: null, fetchedAt: null, mode: null})),
merge: true, threshold: 30000, sort: "default", trackSort: "catalog",
listened: {}, historyMeta: null
};
let discoSelected = null;
let discoTab = "unheard";
let fetchAbort = false;

function loadDisco(){
try { const raw = localStorage.getItem(LS_KEY); return raw? JSON.parse(raw): null;}
catch(e){ return null;}
}
function saveDisco(){
try { localStorage.setItem(LS_KEY, JSON.stringify(discoState));}
catch(e){ setDiscoStatus("dStatus", "保存容量が足りないため、一部のデータを保存できませんでした。", true);}
}
function setDiscoStatus(id, msg, isErr){
const el = d$(id); if(!el) return;
el.textContent = msg || ""; el.classList.toggle("err", !!isErr);
el.style.color = isErr? "var(--accent)": "";
}
function artistByName(name){ return discoState.artists.find(a => a.name === name);}

function aliasIndex(){
const map = new Map();
for (const a of discoState.artists){
map.set(normalizeArtist(a.name), a.name);
for (const al of a.aliases || []) map.set(normalizeArtist(al), a.name);
if (a.artistName) map.set(normalizeArtist(a.artistName), a.name);
}
return map;
}
/* 共有集計から「聴いた曲」を導出する。再パースはしない */
function syncListenedFromAgg(){
if (!agg) return;
const idx = aliasIndex();
const listened = {};
for (const tr of agg.tracks){
const owner = idx.get(normalizeArtist(tr.a));
if (!owner) continue;
const bucket = listened[owner] || (listened[owner] = {});
const rec = bucket[tr.t] || (bucket[tr.t] = [0, 0]);
rec[0] += tr.n;
const mx = tr.maxMs || (tr.n? Math.round(tr.ms / tr.n): 0);
if (mx > rec[1]) rec[1] = mx;
}
discoState.listened = listened;
discoState.historyMeta = { entries: agg.total,
tracks: Object.values(listened).reduce((s, b) => s + Object.keys(b).length, 0),
label: agg.source || ""};
saveDisco();
}
function listenedMap(artist){
const raw = discoState.listened[artist.name] || {};
const map = new Map();
for (const [title, rec] of Object.entries(raw)){
const key = normalizeTitle(title, discoState.merge);
if (!key) continue;
const cur = map.get(key);
if (cur){ cur.plays += rec[0]; cur.maxMs = Math.max(cur.maxMs, rec[1]);}
else map.set(key, { plays: rec[0], maxMs: rec[1]});
}
return map;
}
function rateOf(artist){
if (!artist.catalog) return null;
return computeRate(artist.catalog, listenedMap(artist), discoState.merge, discoState.threshold);
}
function renderDiscoList(){
const rows = discoState.artists.map(a => ({ a, r: rateOf(a)}));
const s = discoState.sort;
if (s === "rateDesc") rows.sort((x,y) => (y.r?.rate ?? -1) - (x.r?.rate ?? -1));
if (s === "rateAsc") rows.sort((x,y) => (x.r?.rate ?? 2) - (y.r?.rate ?? 2));
if (s === "unheardDesc") rows.sort((x,y) => (y.r?.unheardCount ?? -1) - (x.r?.unheardCount ?? -1));
d$("artistList").innerHTML = rows.map(({a, r}) => {
const listenedCount = Object.keys(discoState.listened[a.name] || {}).length;
const meta = a.catalog
? `${r.heardCount} / ${r.total}曲 ・ 未聴${r.unheardCount}曲` +
(a.fetchedAt? ` ・ カタログ ${a.fetchedAt.slice(0,10)}取得`: "")
: (listenedCount? `聴いた曲 ${listenedCount}曲 ・ カタログ未取得`: "カタログ未取得");
const rate = r && r.rate !== null? Math.round(r.rate * 100) + "%": "—";
const width = r && r.rate !== null? Math.round(r.rate * 100): 0;
return `<li><button type="button" class="artist" data-name="${esc(a.name)}">
<span><span class="name">${esc(a.name)}</span><br><span class="meta">${esc(meta)}</span></span>
<span class="rate">${rate}</span>
<span class="ratebar${width===100?" full":""}" aria-hidden="true"><i style="transform:scaleX(${r && r.rate !== null? r.rate: 0})"></i></span>
</button></li>`;
}).join("");
for (const btn of d$("artistList").querySelectorAll(".artist"))
btn.addEventListener("click", () => openDiscoDetail(btn.dataset.name));
}
function openDiscoDetail(name){
discoSelected = name;
const a = artistByName(name);
d$("detail").hidden = false;
d$("dName").textContent = a.name;
d$("cands").innerHTML = "";
setDiscoStatus("dStatus", a.artistId
? `カタログ取得先: ${a.artistName || a.name}（Apple Music）`: "");
renderDiscoDetail();
d$("detail").scrollIntoView({ behavior: "smooth", block: "start"});
}
function renderDiscoDetail(){
const a = artistByName(discoSelected);
if (!a) return;
const r = rateOf(a);
d$("dRate").textContent = r && r.rate !== null? Math.round(r.rate * 100) + "%": "—";
const dBar = d$("dBar");
dBar.classList.toggle("full", !!(r && r.rate === 1));
dBar.firstElementChild.style.transform = `scaleX(${r && r.rate !== null? r.rate: 0})`;
d$("dCounts").textContent = r
? `${r.heardCount} / ${r.total}曲を聴きました（未聴${r.unheardCount}曲）`
: "カタログを取得すると制覇率が出ます";
for (const b of d$("detail").querySelectorAll(".seg button"))
b.setAttribute("aria-pressed", String(b.dataset.tab === discoTab));
const body = d$("tabBody");
if (!a.catalog){ body.innerHTML = `<p class="sub">カタログ未取得。「カタログを取得」を押してください。</p>`; return;}
if (discoTab === "albums"){
const rows = albumRates(a.catalog, listenedMap(a), discoState.merge, discoState.threshold);
body.innerHTML = `<table><thead><tr><th>アルバム</th><th class="num">年</th>
<th class="num">聴いた / 全曲</th><th class="num">制覇率</th></tr></thead><tbody>` +
rows.map(x => `<tr><td>${esc(x.album)}</td><td class="num">${esc(x.year)}</td>
<td class="num">${x.heard} / ${x.total}</td>
<td class="num">${x.rate === null? "—": Math.round(x.rate*100) + "%"}</td></tr>`).join("") +
`</tbody></table>`;
return;
}
const items = sortTracks(discoTab === "unheard"? r.unheard: r.heard, discoState.trackSort);
if (!items.length){
body.innerHTML = `<p class="sub">${discoTab === "unheard"? "未聴曲はありません。全曲制覇です。": "聴いた曲なし。履歴を読み込むか基準を下げてください。"}</p>`;
return;
}
body.innerHTML = `<ul class="tracks">` + items.map(x =>
`<li><span>${esc(x.t)}${x.a? `<br><span class="alb">${esc(x.a)}${x.y? " ・ " + esc(x.y): ""}</span>`: ""}</span>
<span class="plays">${x.plays? x.plays + "回再生": ""}</span></li>`).join("") + `</ul>`;
}
function renderDiscoAll(){
renderDiscoList();
if (discoSelected && !d$("detail").hidden) renderDiscoDetail();
}

const ITUNES = "https://itunes.apple.com";
async function itunesJson(path, onWait){
for (let attempt = 0; ; attempt++){
let res;
try { res = await fetch(ITUNES + path); }
catch(e){ throw new Error("通信に失敗しました。接続を確認して、少し待ってから再取得してください。"); }
if (res.ok) return res.json();
const delay = itunesRetryDelay(res.status, attempt);
if (delay === null){
if (res.status === 403 || res.status === 429)
throw new Error("Apple側の利用制限にかかりました（" + res.status + "）。少し待ってから再取得してください。途中までの結果は保存されています。");
throw new Error("APIエラー（" + res.status + "）。少し待ってから再取得してください。");
}
if (fetchAbort) throw new Error("取得を中止しました。途中までの結果は保存されています。");
if (onWait) onWait(res.status, Math.round(delay / 1000), attempt + 1);
await sleep(delay);
if (fetchAbort) throw new Error("取得を中止しました。途中までの結果は保存されています。");
}
}
function waitStatus(status, sec, nth){
setDiscoStatus("dStatus", "制限のため待機中（" + status + "）。" + sec + "秒後に再試行します（" + nth + "回目）。");
}
async function searchCandidates(artist){
const q = encodeURIComponent(artist.name);
const data = await itunesJson(`/search?term=${q}&media=music&entity=musicArtist&limit=10&country=JP`, waitStatus);
return (data.results || []).filter(r => r.wrapperType === "artist");
}
function sleep(ms){ return new Promise(r => setTimeout(r, ms));}
async function fetchCatalog(artist, mode){
fetchAbort = false;
d$("cancelBtn").hidden = false;
d$("fetchBtn").disabled = true;
const bar = d$("fetchProgress"); bar.style.display = "block";
const fill = bar.querySelector("i");
try {
if (!artist.artistId){
setDiscoStatus("dStatus", "アーティストを検索しています…");
const cands = await searchCandidates(artist);
if (!cands.length) throw new Error("Apple Musicでアーティストが見つかりませんでした。手貼りリストを使ってください。");
const exact = cands.filter(c =>
normalizeArtist(c.artistName) === normalizeArtist(artist.name) ||
(artist.aliases || []).some(al => normalizeArtist(al) === normalizeArtist(c.artistName)));
if (exact.length === 1){
artist.artistId = exact[0].artistId; artist.artistName = exact[0].artistName;
} else {
d$("cands").innerHTML = `<p class="sub">取得先を選んでください。</p>` +
cands.map((c, i) => `<button type="button" data-i="${i}">${esc(c.artistName)}
<span class="note">（${esc(c.primaryGenreName || "ジャンル不明")}）</span></button>`).join("");
setDiscoStatus("dStatus", "候補を選んでください。");
await new Promise(resolve => {
for (const b of d$("cands").querySelectorAll("button"))
b.addEventListener("click", () => {
const c = cands[Number(b.dataset.i)];
artist.artistId = c.artistId; artist.artistName = c.artistName;
d$("cands").innerHTML = ""; resolve();
});
});
}
saveDisco();
}
const songs = new Map();
for (const item of artist.partial? (artist.catalog || []): [])
if (item && item.t) songs.set(normalizeTitle(item.t, false), item);
const doneCollections = new Set(artist.doneCollections || []);
const savePartial = () => {
if (!songs.size) return;
artist.catalog = [...songs.values()];
artist.fetchedAt = new Date().toISOString();
artist.mode = mode; artist.partial = true;
artist.doneCollections = [...doneCollections];
saveDisco();
};
const addSong = (t, a, y) => {
if (!t) return;
const key = normalizeTitle(t, false);
if (key && !songs.has(key)) songs.set(key, { t, a: a || "", y: y || ""});
};
setDiscoStatus("dStatus", "作品一覧を取得しています…");
const albumsData = await itunesJson(
`/lookup?id=${artist.artistId}&entity=album&limit=200&country=JP`, waitStatus);
let collections = (albumsData.results || [])
.filter(r => r.wrapperType === "collection" && r.collectionId);
if (mode === "standard")
collections = collections.filter(c => (c.trackCount || 0) >= 4);
try {
const pop = await itunesJson(
`/lookup?id=${artist.artistId}&entity=song&limit=200&country=JP`, waitStatus);
for (const r of pop.results || [])
if (r.wrapperType === "track")
addSong(r.trackName, r.collectionName, (r.releaseDate || "").slice(0, 4));
} catch(e){ /* album pass still runs */}
let errors = 0;
for (let i = 0; i < collections.length; i++){
if (fetchAbort){ savePartial(); throw new Error("取得を中止しました。途中までの" + songs.size + "曲は保存されています。再取得で続きから取得します。"); }
const c = collections[i];
if (doneCollections.has(c.collectionId)) continue;
fill.style.width = Math.round((i + 1) / Math.max(1, collections.length) * 100) + "%";
setDiscoStatus("dStatus", `取得中… ${i + 1} / ${collections.length} 作品（${songs.size}曲）`);
try {
const data = await itunesJson(
`/lookup?id=${c.collectionId}&entity=song&limit=200&country=JP`, waitStatus);
for (const r of data.results || [])
if (r.wrapperType === "track")
addSong(r.trackName, r.collectionName || c.collectionName,
(r.releaseDate || c.releaseDate || "").slice(0, 4));
doneCollections.add(c.collectionId);
} catch(e){
if (fetchAbort){ savePartial(); throw e; }
errors++;
setDiscoStatus("dStatus", "1作品の取得に失敗しました（" + (e.message || "不明") + "）。続行します。");
}
savePartial();
if (i + 1 < collections.length) await sleep(3000);
}
if (!songs.size) throw new Error("曲が取得できませんでした");
artist.catalog = [...songs.values()];
artist.fetchedAt = new Date().toISOString();
artist.mode = mode;
artist.partial = errors > 0;
artist.doneCollections = errors > 0? [...doneCollections]: [];
saveDisco(); renderDiscoAll();
setDiscoStatus("dStatus",
`カタログ ${artist.catalog.length}曲を取得しました` +
(errors? `（${errors}作品は取得失敗。少し待って再取得すると、続きから補えます）`: "") + "。");
} catch(err){
setDiscoStatus("dStatus", err.message || "取得に失敗しました", true);
} finally {
d$("cancelBtn").hidden = true;
d$("fetchBtn").disabled = false;
setTimeout(() => { bar.style.display = "none"; fill.style.width = "0";}, 600);
}
}

function downloadFile(name, text, type){
const a = document.createElement("a");
a.href = URL.createObjectURL(new Blob([text], { type}));
a.download = name; a.click();
setTimeout(() => URL.revokeObjectURL(a.href), 4000);
}
function unheardList(){
const a = artistByName(discoSelected);
return a && a.catalog? sortTracks(rateOf(a).unheard, discoState.trackSort): [];
}

/* ---------- 制覇率の操作 ---------- */
d$("threshold").value = String(discoState.threshold);
d$("threshold").addEventListener("change", e => {
discoState.threshold = Number(e.target.value); saveDisco(); renderDiscoAll();
});
d$("mergeToggle").checked = discoState.merge;
d$("mergeToggle").addEventListener("change", e => {
discoState.merge = e.target.checked; saveDisco(); renderDiscoAll();
});
d$("sortSel").value = discoState.sort;
d$("sortSel").addEventListener("change", e => {
discoState.sort = e.target.value; saveDisco(); renderDiscoList();
});
d$("addName").addEventListener("keydown", e => { if (e.isComposing || e.keyCode === 229) e.preventDefault();});
d$("addForm").addEventListener("submit", e => {
e.preventDefault();
const name = d$("addName").value.trim();
if (!name) return;
if (!artistByName(name)){
discoState.artists.push({ name, aliases: [], artistId: null, artistName: "",
catalog: null, fetchedAt: null, mode: null});
saveDisco(); renderDiscoList();
}
d$("addName").value = "";
openDiscoDetail(name);
});
d$("dClose").addEventListener("click", () => { d$("detail").hidden = true; discoSelected = null; d$("artistList").scrollIntoView({behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth", block: "start"});});
for (const b of d$("detail").querySelectorAll(".seg button"))
b.addEventListener("click", () => { discoTab = b.dataset.tab; renderDiscoDetail();});
d$("trackSort").value = discoState.trackSort || "catalog";
d$("trackSort").addEventListener("change", e => {
discoState.trackSort = e.target.value; saveDisco(); renderDiscoDetail();
});
d$("fetchBtn").addEventListener("click", () => {
const a = artistByName(discoSelected);
if (a) fetchCatalog(a, d$("fetchMode").value);
});
d$("cancelBtn").addEventListener("click", () => { fetchAbort = true;});
d$("manualBtn").addEventListener("click", () => {
const a = artistByName(discoSelected);
if (!a) return;
const items = d$("manualText").value.split(/\r?\n/).map(line => line.trim()).filter(Boolean)
.map(line => {
const parts = line.split(/\s+\/\s+|\t/);
return { t: parts[0].trim(), a: (parts[1] || "").trim(), y: ""};
});
if (!items.length){ setDiscoStatus("dStatus", "曲名が入力されていません", true); return;}
a.catalog = items; a.fetchedAt = new Date().toISOString(); a.mode = "manual"; a.partial = false; a.doneCollections = [];
saveDisco(); renderDiscoAll();
setDiscoStatus("dStatus", `手貼りリスト ${items.length}曲をカタログにしました。`);
});
d$("exportTxt").addEventListener("click", () => {
const list = unheardList();
if (!list.length){ setDiscoStatus("dStatus", "未聴曲がありません"); return;}
downloadFile(`${discoSelected}-未聴曲.txt`,
list.map(x => x.t + (x.a? ` / ${x.a}`: "")).join("\n") + "\n", "text/plain");
});
d$("exportCsv").addEventListener("click", () => {
const list = unheardList();
if (!list.length){ setDiscoStatus("dStatus", "未聴曲がありません"); return;}
const q = s => `"${String(s).replace(/"/g, '""')}"`;
downloadFile(`${discoSelected}-未聴曲.csv`,
"﻿曲名,アルバム,年\n" + list.map(x => [q(x.t), q(x.a || ""), q(x.y || "")].join(",")).join("\n") + "\n",
"text/csv");
});
d$("copyUnheard").addEventListener("click", async () => {
const list = unheardList();
if (!list.length){ setDiscoStatus("dStatus", "未聴曲がありません"); return;}
try {
await navigator.clipboard.writeText(list.map(x => x.t).join("\n"));
setDiscoStatus("dStatus", `未聴曲 ${list.length}曲をコピーしました。`);
} catch(e){ setDiscoStatus("dStatus", "コピーできませんでした", true);}
});
d$("resetCatalog").addEventListener("click", () => {
const a = artistByName(discoSelected);
if (!a) return;
a.catalog = null; a.fetchedAt = null; a.mode = null; a.partial = false; a.doneCollections = [];
saveDisco(); renderDiscoAll();
setDiscoStatus("dStatus", "カタログを消しました。");
});
d$("removeArtist").addEventListener("click", () => {
discoState.artists = discoState.artists.filter(a => a.name !== discoSelected);
delete discoState.listened[discoSelected];
discoSelected = null; d$("detail").hidden = true;
saveDisco(); renderDiscoList();
});
renderDiscoAll();



/* セクション折りたたみ。開閉状態はlocalStorageに保存する。 */
(function(){
var LS="musicledger-fold-v1";
var state={};
try{state=JSON.parse(localStorage.getItem(LS)||"{}")||{}}catch(e){state={}}
function save(){try{localStorage.setItem(LS,JSON.stringify(state))}catch(e){}}
var DEFAULT_CLOSED={"stats:アーティスト一覧":true};
function isOpen(id){return id in state?!!state[id]:!DEFAULT_CLOSED[id]}
var folds=[]; /* {id,btn,body,section} */
var foldSeq=0;
function countMeta(body){
  var n=body.querySelectorAll("tbody tr").length;
  if(n)return n+"件";
  n=body.querySelectorAll("ul.artists>li,ul.artistlist>li,ul.tracks>li,ol.plays>li").length;
  if(n)return n+"件";
  n=body.querySelectorAll(".era").length;
  if(n)return n+"件";
  return "";
}
function apply(f){
  var open=isOpen(f.id);
  f.btn.setAttribute("aria-expanded",open?"true":"false");
  f.body.hidden=!open;
  if(f.section)f.section.classList.toggle("fold-closed",!open);
  var meta=countMeta(f.body);
  if(f.meta.textContent!==meta)f.meta.textContent=meta;
}
function makeFold(id,heading,body,section){
  var title=heading.textContent.trim();
  heading.textContent="";
  heading.classList.add("fold-h");
  var btn=document.createElement("button");
  btn.type="button";btn.className="fold-head";
  if(!body.id)body.id="fold-body-"+(++foldSeq);
  btn.setAttribute("aria-controls",body.id);
  var t=document.createElement("span");t.className="fold-title";t.textContent=title;
  var meta=document.createElement("span");meta.className="fold-meta";
  var chev=document.createElement("span");chev.className="fold-chev";chev.setAttribute("aria-hidden","true");
  btn.appendChild(t);btn.appendChild(meta);btn.appendChild(chev);
  heading.appendChild(btn);
  body.classList.add("fold-body");
  var f={id:id,btn:btn,body:body,meta:meta,section:section||null};
  btn.addEventListener("click",function(){state[id]=!isOpen(id);save();apply(f)});
  folds.push(f);apply(f);
  return f;
}
function wrapAfter(heading){
  var body=document.createElement("div");
  var n=heading.nextSibling;
  while(n){var next=n.nextSibling;body.appendChild(n);n=next}
  heading.parentNode.insertBefore(body,heading.nextSibling);
  return body;
}
/* 静的セクション(h2)。統計のランキングは操作部を含むため対象外(配下のh3を個別に畳む) */
document.querySelectorAll("section").forEach(function(sec){
  if(sec.id==="disco-detail")return;
  var h2=sec.querySelector(":scope > h2");
  if(!h2||h2.textContent.trim()==="ランキング")return;
  var id="sec:"+(sec.id||h2.textContent.trim());
  makeFold(id,h2,wrapAfter(h2),sec);
});
/* 制覇率詳細のh3(カタログ/曲の一覧) */
(function(){
  var sec=document.getElementById("disco-detail");if(!sec)return;
  Array.prototype.slice.call(sec.querySelectorAll(":scope > h3")).forEach(function(h3){
    var body=document.createElement("div");
    var n=h3.nextSibling;
    while(n&&!(n.nodeType===1&&n.tagName==="H3")){var next=n.nextSibling;body.appendChild(n);n=next}
    sec.insertBefore(body,h3.nextSibling);
    makeFold("disco:"+h3.textContent.trim(),h3,body,null);
  });
})();
/* アーティスト一覧(最大50組)は見出しを付けて既定で閉じる */
(function(){
  var out=document.getElementById("artistListOut");if(!out)return;
  var h3=document.createElement("h3");h3.textContent="アーティスト一覧";
  out.parentNode.insertBefore(h3,out);
  var f=makeFold("stats:アーティスト一覧",h3,out,null);
  var search=document.getElementById("artistSearch");
  if(search)search.addEventListener("input",function(){
    if(search.value.trim()&&!isOpen(f.id)){state[f.id]=true;save();apply(f)}
  });
})();
/* 動的描画されるh3(ランキング・グラフ・スキップ表・詳細内) */
function foldH3s(container,prefix){
  if(!container)return;
  Array.prototype.slice.call(container.querySelectorAll(":scope > h3")).forEach(function(h3){
    if(h3.classList.contains("fold-h"))return;
    var body=document.createElement("div");
    var n=h3.nextSibling;
    while(n&&!(n.nodeType===1&&n.tagName==="H3")){var next=n.nextSibling;body.appendChild(n);n=next}
    container.insertBefore(body,h3.nextSibling);
    var key=h3.textContent.trim().replace(/（[^）]*）/g,"");
    makeFold(prefix+":"+key,h3,body,null);
  });
}
function scan(){
  foldH3s(document.getElementById("statsOut"),"stats");
  foldH3s(document.getElementById("skipOut"),"skip");
  var detail=document.querySelector("#detailOut .detailbox");
  if(detail)foldH3s(detail,"detail");
  folds=folds.filter(function(f){return document.contains(f.btn)});
  folds.forEach(apply);
}
var queued=false;
new MutationObserver(function(){
  if(queued)return;queued=true;
  requestAnimationFrame(function(){queued=false;scan()});
}).observe(document.body,{childList:true,subtree:true});
/* 目次・掘り起こしから飛ぶときは対象セクションを開く */
document.addEventListener("click",function(e){
  var a=e.target.closest?e.target.closest('a[href^="#"]'):null;
  if(!a)return;
  var id="sec:"+a.getAttribute("href").slice(1);
  if(id in DEFAULT_CLOSED||folds.some(function(f){return f.id===id})){
    if(!isOpen(id)){state[id]=true;save();folds.forEach(apply)}
  }
});
scan();
})();

  window.goData=goData;
  window.__ml={showTab:showTab};
  return window.__ml;
}
// テスト用にコア関数を公開する（ブラウザでは使わない）
export const __coreForTest = null;
