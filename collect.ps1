# Adds one row per completed hour to data/hourly.csv. Runs on GitHub Actions; no keys needed.
param([string]$From='', [string]$To='', [string]$Out='data/hourly.csv', [switch]$DryRun)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
$inv=[Globalization.CultureInfo]::InvariantCulture
[Threading.Thread]::CurrentThread.CurrentCulture=$inv
Set-Location $PSScriptRoot
$HKT='0xcf010ba185fd6ee6027b141e2c32614d673f8258'
$PM='0x360e68faccca8ca495c1b759fd9eee466db9fb32'
$MAINPOOL='0xdc2f8c6d0a436fd2fb35c1003caf4acb25da7b58bd1475c7039917a30cb3ad59'
$SWAP='0x40e9cecb9f5f1f1c5b9c97dec2917b7ee92e57ba5563708daca94dd84ad7112f'
$TRANSFER='0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef'
$INIT='0xdd466e674ea557f56295e2d0218a125ea4b4f0f6f3307b95f85e6110838d6438'
$SENTRY=@('0xcf44b151aee1ef69677f24caded4d2d61b0d45bd','0x802ee2d4fd825075ca133d406214905033504314')
$SENTRYT=@('0xcade550e57087894217b264f08abbaf50b83ab48064996695702ea47a5343b1d','0x2e144cbeb90a7ddaad7ace1357f5f9b26306fd21cec1734dfc85a1b85f48d238')
$KRAKTHOOK='dbb6eae350374ab9c6b5fc65f00b8f3532cd60cc'
$ZERO='0x0000000000000000000000000000000000000000'
$SENTRYPM='0x6e4723a612831afb9f5b2a5ae22723c37aab9560'
$SENTRYTOK='0x33fff28d963ecd1af7bfcffd271b688a137d46b8'
$SENTRYPOOL='0x646984d72c4442f3c1e645020039bc2a8d7edb1e3683245b7b39c264ea8994af'
$WETH='0x4200000000000000000000000000000000000006'
$MAJ=@('0x73e0c0d45e048d25fc26fa3159b0aa04bfa4db98','0x0200c29006150606b650577bbe7b6248f58470c1','0xebadb0ec09651afc67db9038393fc7d3fcba9668','0x2d270e6886d130d724215a266106e6832161eaed','0xe343167631d89b6ffc58b88d6b7fb0228795491d')
$EARLY=1797465600   # 17 Dec 2026 00:00 UTC
$RPC=@('https://rpc-qnd.inkonchain.com','https://rpc-gel.inkonchain.com')
$sentryPx=0
$epoch=[DateTime]::SpecifyKind([DateTime]'1970-01-01','Utc')
function Ts([DateTime]$d){[long]($d.ToUniversalTime()-$epoch).TotalSeconds}
function Web($url){ for($i=0;$i -lt 5;$i++){ try{ $r=Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 60; if($r.Content -is [byte[]]){return [Text.Encoding]::UTF8.GetString($r.Content)}; return $r.Content }catch{ $e="$_"; Start-Sleep (3*($i+1)) } }; throw "GET $url failed: $e" }
function Rpc($body,[int]$node=-1){ for($i=0;$i -lt 7;$i++){ $u=if($node -ge 0){$RPC[$node]}else{$RPC[$i%2]}
  try{ $r=Invoke-WebRequest $u -Method Post -ContentType 'application/json' -Body $body -UseBasicParsing -TimeoutSec 40
    $t=$r.Content; if($t -is [byte[]]){$t=[Text.Encoding]::UTF8.GetString($t)}
    if($t -match '"error"\s*:\s*\{'){ throw $t.Substring(0,[Math]::Min(200,$t.Length)) }; Start-Sleep -Milliseconds 250; return $t }catch{ $e="$_"; Start-Sleep (2*($i+1)) } }; throw "RPC failed: $e" }
function Logs($addr,$topics,$a,$z){ # returns objects: block, tx, topics[], data
  $f=@{fromBlock=('0x{0:x}' -f $a);toBlock=('0x{0:x}' -f $z);topics=$topics}; if($addr){$f.address=$addr}
  $mk={param($p,$q) $f.fromBlock='0x{0:x}' -f $p; $f.toBlock='0x{0:x}' -f $q; @{jsonrpc='2.0';id=1;method='eth_getLogs';params=@($f)}|ConvertTo-Json -Depth 8 -Compress}
  try{ $t=Rpc (& $mk $a $z) 0 }catch{ $t=''; for($p=$a;$p -le $z;$p+=1000){ $t+=Rpc (& $mk $p ([Math]::Min($p+999,$z))) 1 } }   # second node allows 1,000 blocks a call
  $o=New-Object Collections.Generic.List[object]
  foreach($m in [regex]::Matches($t,'\{"address"[^{}]*\}|\{[^{}]*"address"[^{}]*\}')){ $s=$m.Value
    $tp=[regex]::Match($s,'"topics":\s*\[([^\]]*)\]').Groups[1].Value -replace '["\s]','' -split ','
    $o.Add([pscustomobject]@{block=[Convert]::ToInt64([regex]::Match($s,'"blockNumber":\s*"(0x[0-9a-f]+)"').Groups[1].Value,16);idx=[Convert]::ToInt64([regex]::Match($s,'"logIndex":\s*"(0x[0-9a-f]+)"').Groups[1].Value,16);tx=[regex]::Match($s,'"transactionHash":\s*"(0x[0-9a-f]+)"').Groups[1].Value;topics=$tp;data=[regex]::Match($s,'"data":\s*"0x([0-9a-f]*)"').Groups[1].Value}) }
  ,$o }
$two256=[bigint]::Pow(2,256); $two255=[bigint]::Pow(2,255)
function Word($d,$i){ [bigint]::Parse('0'+$d.Substring($i*64,64),[Globalization.NumberStyles]::HexNumber) }
function SWord($d,$i){ $v=Word $d $i; if($v -ge $two255){$v-=$two256}; [double]$v }
function Senders($txs){ $w=@{}; $l=@($txs|Select-Object -Unique)
  for($i=0;$i -lt $l.Count;$i+=40){ $p=$l[$i..([Math]::Min($i+39,$l.Count-1))]; $n=0
    $b='['+(($p|ForEach-Object{$n++;'{"jsonrpc":"2.0","id":'+$n+',"method":"eth_getTransactionByHash","params":["'+$_+'"]}'}) -join ',')+']'
    foreach($m in [regex]::Matches((Rpc $b),'"from":\s*"(0x[0-9a-f]+)"')){$w[$m.Groups[1].Value]=1} }
  $w.Count }

# --- where are we ---
$cols='hour,price_eth,eth_usd,pons_usd,buy_eth,sell_eth,pool_eth,pool_hkt,buyers,first_buyers,hkt_bought,early_sold,other_sold,revenue_usd,buyback_usd,vol_new_eth,vol_old_eth,hookit_launches,hookit_wallets,sentry_launches,sentry_wallets,krakt_launches,krakt_wallets,top10_hkt,coins50k,ink_tokens_usd,sentry_vol_eth,krakt_vol_eth,bot_vol_eth,bot_coins,other_vol_eth' -split ','
$rows=@(Import-Csv data/hourly.csv)
$last=[DateTime]::Parse($rows[-1].hour,$inv,'AdjustToUniversal')
$lb=Rpc '{"jsonrpc":"2.0","id":1,"method":"eth_getBlockByNumber","params":["latest",false]}'
$headBlock=[Convert]::ToInt64([regex]::Match($lb,'"number":\s*"(0x[0-9a-f]+)"').Groups[1].Value,16)
$headTs=[Convert]::ToInt64([regex]::Match($lb,'"timestamp":\s*"(0x[0-9a-f]+)"').Groups[1].Value,16)
$h0=if($From){[DateTime]::Parse($From,$inv,'AdjustToUniversal')}else{$last.AddHours(1)}
$h1=if($To){[DateTime]::Parse($To,$inv,'AdjustToUniversal')}else{$epoch.AddSeconds([Math]::Floor(($headTs-60)/3600)*3600-3600)}
if($h0 -gt $h1){ "Nothing new. Last hour $($rows[-1].hour)"; return }
if(!$From -and ($h1-$h0).TotalHours -gt 30){ $h1=$h0.AddHours(30) }   # catch up in steps

# --- wallets already seen ---
$seen=@{}; foreach($l in [IO.File]::ReadLines("$PSScriptRoot/state/wallets.csv")){ $p=$l.Split(','); if($p[1] -match '^\d+$'){$seen[$p[0]]=[long]$p[1]} }
$newSeen=New-Object Collections.Generic.List[string]
$top10=@(Get-Content state/top10.txt|Where-Object{$_ -match '^0x'}|ForEach-Object{$_.Trim()})
$riv=@{}; foreach($l in [IO.File]::ReadLines("$PSScriptRoot/state/rivals.csv")){ $p=$l.Split(','); if($p.Count -eq 2){$riv[$p[0]]=$p[1]} }
$newRiv=New-Object Collections.Generic.List[string]
$oth=@{}; foreach($l in [IO.File]::ReadLines("$PSScriptRoot/state/others.csv")){ $p=$l.Split(","); if($p.Count -eq 3){$oth[$p[0]]=@([int]$p[1],[long]$p[2])} }   # coins launched without the three launchpads: pool, ETH side, last trade

# --- Hookit: launches, token values, fees ---
$L=New-Object Collections.Generic.List[object]
foreach($s in ((Web 'https://www.hookit.fun/api/launches') -split '\},(?=\{"id":)')){
  $g={param($k)[regex]::Match($s,'"'+$k+'":\s*"?([^",}]*)').Groups[1].Value}
  $at=&$g 'launchedAt'; if($at -notmatch '^\d+$'){continue}
  $L.Add([pscustomobject]@{at=[long]$at;pool=(&$g 'poolId').ToLower();token=(&$g 'contractAddress').ToLower();who=(&$g 'creator').ToLower();mc=[double]('0'+(&$g 'marketCap'));vol=[double]('0'+(&$g 'volume24h'));eth=((&$g 'quoteAsset') -eq 'ETH' -and (&$g 'tokenIsCurrency0') -eq 'false');hkt=((&$g 'quoteAsset') -eq 'HKT');t0=((&$g 'tokenIsCurrency0') -eq 'true')}) }
if($L.Count -lt 2500){ throw "Hookit returned only $($L.Count) launches" }
$now=[long]$headTs
$coins=@($L|Where-Object{$_.token -ne $HKT -and $_.mc -ge 50000 -and $_.vol -ge 10000 -and $now-$_.at -ge 86400}).Count
$ps=Web 'https://www.hookit.fun/api/protocol-stats'
$hs=[regex]::Match($ps,'"hourly":\[(.*?)\]').Groups[1].Value; $rev=@{}
$ent=[regex]::Matches($hs,'\{"label":"(\d\d):00","buybackUsd":([\d.eE+-]+),.*?"revenueUsd":([\d.eE+-]+)')
$upd=[regex]::Match($ps,'"updatedAt":(\d+)').Groups[1].Value
$t=[Math]::Floor([long]$upd/3600); $first=$true; $prev=0
for($i=$ent.Count-1;$i -ge 0 -and $i -gt $ent.Count-60;$i--){ $hh=[int]$ent[$i].Groups[1].Value
  if($first){ $t-=(($t%24)-$hh+24)%24; $first=$false }else{ $g=($prev-$hh+24)%24; if($g -eq 0){$g=24}; $t-=$g }
  $prev=$hh; $rev[[long]$t]=@($ent[$i].Groups[3].Value,$ent[$i].Groups[2].Value) }

# --- prices, and token trading across Ink (last 24h snapshot, newest hour only) ---
$px=@{}
$cg=Web ("https://coins.llama.fi/chart/coingecko:pons,coingecko:ethereum?start=$(Ts $h0)&span=$([int]($h1-$h0).TotalHours+2)&period=1h")
foreach($c in 'pons','ethereum'){ $seg=[regex]::Match($cg,'"coingecko:'+$c+'":\{.*?"prices":\[(.*?)\]').Groups[1].Value
  foreach($m in [regex]::Matches($seg,'"timestamp":(\d+),"price":([\d.eE+-]+)')){ $px["$c$([Math]::Floor(([long]$m.Groups[1].Value+600)/3600))"]=$m.Groups[2].Value } }
$ink=''
if(!$From){ try{ $maj='^(WETH|ETH|USDC|USD.?0|USDT0|USDG|kBTC|GHO|weETH|wstETH|ezETH|rsETH|SolvBTC|khype|USDC\.e|sUSDC|USDe|sUSDe)$'; $sum=0.0
  for($p=1;$p -le 5;$p++){ $g=Web "https://api.geckoterminal.com/api/v2/networks/ink/pools?page=$p&sort=h24_volume_usd_desc"
    foreach($s in ($g -split '(?=\{"id":"ink_)')){ $n=[regex]::Match($s,'"name":"([^"]*)"').Groups[1].Value; $v=[regex]::Match($s,'"volume_usd":\{[^}]*"h24":"([\d.]+)"').Groups[1].Value
      if(!$n -or !$v){continue}; $a=($n -split ' / ')[0]; $b=((($n -split ' / ')+'')[1] -split ' ')[0]
      if(($a -match $maj -and $b -match $maj) -or $n -match '^w\w+x /'){continue}; $sum+=[double]$v }
    Start-Sleep 3 }
  $ink='{0:f0}' -f $sum }catch{ "Ink token trading skipped: $_" }}

# --- one row per hour ---
$made=@()
for($h=$h0;$h -le $h1;$h=$h.AddHours(1)){
 try{
  $t0=Ts $h; $hid=[long]($t0/3600); $a=$headBlock-($headTs-$t0); $z=$a+3599
  # HKT pool
  $sw=Logs $PM @($SWAP,$MAINPOOL) $a $z
  $buy=0.0;$sell=0.0;$price=[double]$rows[-1].price_eth;$liq=@();$q=0.0
  foreach($s in ($sw|Sort-Object block,idx)){ $e=(SWord $s.data 0)/1e18; if($e -lt 0){$buy-=$e}else{$sell+=$e}; $q=[double](Word $s.data 2)/[Math]::Pow(2,96); if($q -gt 0){$price=1/($q*$q)}; $liq+=[double](Word $s.data 3) }
  $q=1/[Math]::Sqrt($price)
  if($liq.Count){ $lq=@($liq|Sort-Object)[[int][Math]::Floor($liq.Count/2)]; $pe=$lq/$q/1e18; $ph=$lq*$q/1e18 }else{ $pe=[double]$rows[-1].pool_eth; $ph=[double]$rows[-1].pool_hkt }
  # HKT transfers: who really bought and sold, per transaction
  $tr=Logs $HKT @(,$TRANSFER) $a $z
  $swapped=@{}; foreach($s in $sw){$swapped[$s.tx]=1}
  $by=@{};$fresh=@{};$hb=0.0;$es=0.0;$os=0.0
  foreach($g in ($tr|Group-Object tx)){ $n=@{};$pool=$false
    foreach($x in $g.Group){ $f='0x'+$x.topics[1].Substring(26);$to='0x'+$x.topics[2].Substring(26);$v=[double](Word $x.data 0)/1e18
      $n[$f]=[double]$n[$f]-$v;$n[$to]=[double]$n[$to]+$v; if($f -eq $PM -or $to -eq $PM){$pool=$true}
      if($to -ne $ZERO -and !$seen.ContainsKey($to)){ $seen[$to]=$t0;$fresh[$to]=1;$newSeen.Add("$to,$t0") } }
    if(!$pool -or !$swapped.ContainsKey($g.Name)){continue}   # moving liquidity in or out is not a trade
    $w=@($n.GetEnumerator()|Where-Object{$_.Key -ne $PM}|Sort-Object Value); if(!$w.Count){continue}
    if([double]$n[$PM] -lt 0 -and $w[-1].Value -gt 0 -and $w[-1].Key -ne $ZERO){ $hb+=$w[-1].Value; if($w[-1].Value -ge 1000){$by[$w[-1].Key]=1} }
    elseif([double]$n[$PM] -gt 0 -and $w[0].Value -lt 0 -and $w[0].Key -ne $ZERO){ if($seen[$w[0].Key] -and $seen[$w[0].Key] -lt $EARLY){$es-=$w[0].Value}else{$os-=$w[0].Value} } }
  $fb=@($by.Keys|Where-Object{$seen[$_] -ge $t0 -and $seen[$_] -lt $t0+3600}).Count
  # other Hookit tokens (priced in ETH or HKT; HKT amounts converted at this hour's price)
  $age=@{};$side=@{}; foreach($c in $L){ if(($c.eth -or $c.hkt) -and $c.token -ne $HKT -and $c.pool -match '^0x[0-9a-f]{64}$' -and $c.at -lt $t0+3600){$age[$c.pool]=$c.at; if($c.hkt){$side[$c.pool]=$(if($c.t0){1}else{0})}} }
  $ids=@($age.Keys);$vn=0.0;$vo=0.0
  for($i=0;$i -lt $ids.Count;$i+=700){ $part=@($ids[$i..([Math]::Min($i+699,$ids.Count-1))])
    foreach($s in (Logs $PM @($SWAP,$part) $a $z)){ $pid0=$s.topics[1]; if($side.ContainsKey($pid0)){$v=[Math]::Abs((SWord $s.data $side[$pid0])/1e18)*$price}else{$v=[Math]::Abs((SWord $s.data 0)/1e18)}; if($t0-$age[$s.topics[1]] -ge 259200){$vo+=$v}else{$vn+=$v} } }
  # rival launchpads' trading volume, and coins traded only by bots
  foreach($x in (Logs $SENTRYPM @(,$INIT) $a $z)){ $c0='0x'+$x.topics[2].Substring(26);$c1='0x'+$x.topics[3].Substring(26); $k=if($c0 -eq $SENTRYTOK){'S0'}elseif($c1 -eq $SENTRYTOK){if($c0 -eq $ZERO){'X'}else{'S1'}}elseif($c0 -ne $ZERO -or $MAJ -contains $c1){'X'}else{''}
    if($k -and !$riv.ContainsKey($x.topics[1])){$riv[$x.topics[1]]=$k;$newRiv.Add("$($x.topics[1]),$k")} }
  $ini=Logs $PM @(,$INIT) ($a-3600) $z; $two=@{}
  foreach($x in $ini){ $c0='0x'+$x.topics[2].Substring(26);$c1='0x'+$x.topics[3].Substring(26); $eth0=($c0 -eq $ZERO -or $c0 -eq $WETH)
    if($x.data -match $KRAKTHOOK){ $k=if($eth0){'K0'}elseif($c1 -eq $WETH){'K1'}else{''}; if($k -and $MAJ -notcontains $(if($eth0){$c1}else{$c0}) -and !$riv.ContainsKey($x.topics[1])){$riv[$x.topics[1]]=$k;$newRiv.Add("$($x.topics[1]),$k")} }
    elseif($c0 -eq $ZERO -and $x.data.Substring(128,64) -match '^0+$'){ $fee=[Convert]::ToInt64($x.data.Substring(56,8),16); if($fee -eq 0 -or $fee -eq 10000){ if(!$two[$c1]){$two[$c1]=@{}}; $two[$c1]["$fee"]=$x.topics[1] } } }
  $sv=0.0;$sq=0.0;$pe1=0.0;$pt1=0.0
  foreach($s in (Logs $SENTRYPM @(,$SWAP) $a $z)){ $id=$s.topics[1]; $x0=[Math]::Abs((SWord $s.data 0)/1e18)
    if($id -eq $SENTRYPOOL){$pe1+=$x0;$pt1+=[Math]::Abs((SWord $s.data 1)/1e18);continue}
    $k=$riv[$id]; if($k -eq 'X'){continue}elseif($k -eq 'S0'){$sq+=$x0}elseif($k -eq 'S1'){$sq+=[Math]::Abs((SWord $s.data 1)/1e18)}elseif($x0 -lt 100){$sv+=$x0} }
  if($pt1 -gt 0){$script:sentryPx=$pe1/$pt1}; if($sentryPx){$sv+=$sq*$sentryPx}
  $kv=0.0; $kid=@($riv.Keys|Where-Object{$riv[$_] -like 'K*'})
  for($i=0;$i -lt $kid.Count;$i+=700){ foreach($s in (Logs $PM @($SWAP,@($kid[$i..([Math]::Min($i+699,$kid.Count-1))])) $a $z)){ $kv+=[Math]::Abs((SWord $s.data $(if($riv[$s.topics[1]] -eq 'K1'){1}else{0}))/1e18) } }
  $bv=0.0;$bc=@{}; $bid=@{}; foreach($k in $two.Keys){ if($two[$k].Count -eq 2){ foreach($q1 in $two[$k].Values){$bid[$q1]=$k} } }
  $bk=@($bid.Keys); for($i=0;$i -lt $bk.Count;$i+=700){ foreach($s in (Logs $PM @($SWAP,@($bk[$i..([Math]::Min($i+699,$bk.Count-1))])) $a $z)){ $bv+=[Math]::Abs((SWord $s.data 0)/1e18); $bc[$bid[$s.topics[1]]]=1 } }
  # every other coin: launched directly or on smaller sites
  $hp=@{}; foreach($c in $L){$hp[$c.pool]=1}
  foreach($x in $ini){ $c0='0x'+$x.topics[2].Substring(26);$c1='0x'+$x.topics[3].Substring(26);$id=$x.topics[1]; $sd=if($c0 -eq $ZERO -or $c0 -eq $WETH){0}elseif($c1 -eq $WETH){1}else{-1}; $tk=if($sd -eq 0){$c1}else{$c0}
    if($sd -lt 0 -or $tk -eq $WETH -or $tk -eq $HKT -or $MAJ -contains $tk -or $hp[$id] -or $riv.ContainsKey($id) -or $x.data -match $KRAKTHOOK -or $oth.ContainsKey($id)){continue}; $oth[$id]=@($sd,$t0) }
  foreach($k in $bk){$oth.Remove($k)}
  foreach($k in @($oth.Keys)){ if($t0-$oth[$k][1] -gt 259200){$oth.Remove($k)} }
  $ov=0.0; $ok=@($oth.Keys)
  for($i=0;$i -lt $ok.Count;$i+=700){ foreach($s in (Logs $PM @($SWAP,@($ok[$i..([Math]::Min($i+699,$ok.Count-1))])) $a $z)){ $id=$s.topics[1]; $v=[Math]::Abs((SWord $s.data $oth[$id][0])/1e18); if($v -lt 200){$ov+=$v}; $oth[$id]=@($oth[$id][0],$t0) } }
  # launches
  $hl=@($L|Where-Object{$_.at -ge $t0 -and $_.at -lt $t0+3600}); $hw=@($hl|ForEach-Object{$_.who}|Select-Object -Unique).Count
  $sl=@(Logs $SENTRY @(,$SENTRYT) $a $z|ForEach-Object{$_}|ForEach-Object{$_.tx}|Select-Object -Unique)
  $kl=@(Logs $PM @(,$INIT) $a $z|ForEach-Object{$_}|Where-Object{$_.data -match $KRAKTHOOK}|ForEach-Object{$_.tx}|Select-Object -Unique)
  $sws=if($sl.Count){Senders $sl}else{0}; $kws=if($kl.Count){Senders $kl}else{0}
  # top 10 balance at the end of the hour
  $n=0; $b='['+(($top10|ForEach-Object{$n++;'{"jsonrpc":"2.0","id":'+$n+',"method":"eth_call","params":[{"to":"'+$HKT+'","data":"0x70a08231000000000000000000000000'+$_.Substring(2)+'"},"0x'+('{0:x}' -f $z)+'"]}'}) -join ',')+']'
  $bal=0.0; $ms=[regex]::Matches((Rpc $b),'"result":\s*"0x([0-9a-f]{64})"'); if($ms.Count -ne $top10.Count){throw "top 10 balances: got $($ms.Count)"}
  foreach($m in $ms){$bal+=[double](Word $m.Groups[1].Value 0)/1e18}
  $isNew=($h -eq $h1 -and ($headTs-$t0) -lt 3*3600)
  $r=[ordered]@{hour=$h.ToString('yyyy-MM-ddTHH:00')+'Z';price_eth=$price.ToString('g6',$inv);eth_usd=$px["ethereum$hid"];pons_usd=$px["pons$hid"];buy_eth='{0:f4}'-f$buy;sell_eth='{0:f4}'-f$sell;pool_eth='{0:f2}'-f$pe;pool_hkt='{0:f0}'-f$ph;buyers=$by.Count;first_buyers=$fb;hkt_bought='{0:f0}'-f$hb;early_sold='{0:f0}'-f$es;other_sold='{0:f0}'-f$os;revenue_usd=0;buyback_usd=0;vol_new_eth='{0:f4}'-f$vn;vol_old_eth='{0:f4}'-f$vo;hookit_launches=$hl.Count;hookit_wallets=$hw;sentry_launches=$sl.Count;sentry_wallets=$sws;krakt_launches=$kl.Count;krakt_wallets=$kws;top10_hkt='{0:f0}'-f$bal;coins50k=$(if($isNew){$coins}else{''});ink_tokens_usd=$(if($isNew){$ink}else{''});sentry_vol_eth='{0:f4}'-f$sv;krakt_vol_eth='{0:f4}'-f$kv;bot_vol_eth='{0:f4}'-f$bv;bot_coins=$bc.Count;other_vol_eth='{0:f4}'-f$ov}
  if($rev.ContainsKey($hid)){ $r.revenue_usd=$rev[$hid][0]; $r.buyback_usd=$rev[$hid][1] }
  $o=[pscustomobject]$r; $made+=$o; if(!$From){$rows+=$o}
  "$($r.hour) price $($r.price_eth) buy $($r.buy_eth) sell $($r.sell_eth) buyers $($by.Count) launches $($hl.Count)/$($sl.Count)/$($kl.Count) new $($r.vol_new_eth) old $($r.vol_old_eth) sentry $($r.sentry_vol_eth) krakt $($r.krakt_vol_eth) bots $($r.bot_vol_eth) other $($r.other_vol_eth)"
 }catch{ "::warning::Stopped at $h : $_"; if(!$made.Count){throw}; break }   # keep the hours already done
}
if($DryRun){ $made|Format-List|Out-String -Width 200; return }
# fill or overwrite requested hours; refresh fees for recent hours, which Hookit can revise
$map=[ordered]@{}; foreach($r in $rows){$map[$r.hour]=$r}; foreach($r in $made){$map[$r.hour]=$r}
foreach($k in @($map.Keys)){ $hid=[long]((Ts ([DateTime]::Parse($k,$inv,'AdjustToUniversal')))/3600); if($hid -ge [Math]::Floor($now/3600)-24 -and $rev.ContainsKey($hid)){ $map[$k].revenue_usd=$rev[$hid][0]; $map[$k].buyback_usd=$rev[$hid][1] } }
$utf=New-Object Text.UTF8Encoding($false)
$txt=New-Object Text.StringBuilder; [void]$txt.Append(($cols -join ',')+"`n")
foreach($k in ($map.Keys|Sort-Object)){ $r=$map[$k]; [void]$txt.Append((($cols|ForEach-Object{$r.$_}) -join ',')+"`n") }
[IO.File]::WriteAllText("$PSScriptRoot/$Out",$txt.ToString(),$utf)
if($newSeen.Count -and !$From){ [IO.File]::AppendAllText("$PSScriptRoot/state/wallets.csv",($newSeen -join "`n")+"`n",$utf) }
if(!$From){ [IO.File]::WriteAllText("$PSScriptRoot/state/others.csv",((@($oth.Keys|Sort-Object)|ForEach-Object{"$_,$($oth[$_][0]),$($oth[$_][1])"}) -join "`n")+"`n",$utf) }
if($newRiv.Count){ [IO.File]::AppendAllText("$PSScriptRoot/state/rivals.csv",($newRiv -join "`n")+"`n",$utf) }
"Wrote $($made.Count) hours. New wallets $($newSeen.Count)."
