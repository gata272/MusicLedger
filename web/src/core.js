// 集計コア（現行版から抽出。legacy.js内の同コードと同一）。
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
export { pad2, dateKeyOf, monthKeyOf, createBuilder, addEntry, finalizeBuilder, monthList, dominantOfMonth, computeEras, prevMonth, buriedTracks, comebackArtists, monthDiff, skipStats, anniversaries, stripDay, daySummary, inRange, periodStats, artistStats, trackStats, itunesRetryDelay };
