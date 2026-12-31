# Refreshes data/daily.csv (long format: date,chain,metric,value). Complete UTC days only. A source that fails keeps its old rows.
$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
$inv=[Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture=$inv
Set-Location $PSScriptRoot
$epoch=[DateTime]::SpecifyKind([DateTime]'1970-01-01','Utc'); $out="$PSScriptRoot/data/daily.csv"
$today=[Math]::Floor(([DateTime]::UtcNow-$epoch).TotalDays); $from=$today-45
function Web($url){ for($i=0;$i -lt 3;$i++){ try{ $r=Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 60; if($r.Content -is [byte[]]){return [Text.Encoding]::UTF8.GetString($r.Content)}; return $r.Content }catch{ $e="$_"; Start-Sleep (3*($i+1)) } }; throw "GET $url failed: $e" }
$map=@{}; if(Test-Path $out){ Import-Csv $out|ForEach-Object{ $map["$($_.date),$($_.chain),$($_.metric)"]=$_.value } }
$y=$epoch.AddDays($today-1).ToString("yyyy-MM-dd"); if(@($map.Keys|Where-Object{$_.StartsWith($y)}).Count -ge 24){ "Daily data already has $y"; return }
function Put([double]$sec,$chain,$metric,$v){ $d=[Math]::Floor($sec/86400); if($d -ge $from -and $d -lt $today -and "$v" -ne ''){ $map[$epoch.AddDays($d).ToString('yyyy-MM-dd')+",$chain,$metric"]=([double]$v).ToString('g8',$inv) } }
function Try-Source($name,[scriptblock]$b){ try{ & $b }catch{ "::warning::$name skipped: $_" } }
$chains=@(@{k='ink';l='Ink'},@{k='base';l='Base'},@{k='robinhood';l='Robinhood%20Chain'})
foreach($c in $chains){ $k=$c.k; $l=$c.l
  Try-Source "$k trading volume" { $t=Web "https://api.llama.fi/overview/dexs/${l}?excludeTotalDataChartBreakdown=true"
    $s=[regex]::Match($t,'"totalDataChart":\[(\[.*?\])\]').Groups[1].Value; foreach($m in [regex]::Matches($s,'\[(\d+),([\d.eE+-]+)\]')){ Put $m.Groups[1].Value $k 'dex_usd' $m.Groups[2].Value } }
  Try-Source "$k deposits" { foreach($m in [regex]::Matches((Web "https://api.llama.fi/v2/historicalChainTvl/$l"),'"date":(\d+),"tvl":([\d.eE+-]+)')){ Put $m.Groups[1].Value $k 'tvl_usd' $m.Groups[2].Value } }
  Try-Source "$k stablecoins" { foreach($m in [regex]::Matches((Web "https://stablecoins.llama.fi/stablecoincharts/$l"),'"date":"(\d+)".*?"totalCirculatingUSD":\{"peggedUSD":([\d.eE+-]+)')){ Put $m.Groups[1].Value $k 'stables_usd' $m.Groups[2].Value } }
  foreach($g in @(@('daa','users'),@('txcount','txs'),@('fees','chain_fees_usd'))){ $id=$g[0];$mt=$g[1]
    Try-Source "$k $mt" { $t=(Web "https://api.growthepie.com/v1/metrics/chains/$k/$id.json") -replace '\s',''
      $s=[regex]::Match($t,'"daily":\{.*?"data":\[(\[.*?\])\]').Groups[1].Value; foreach($m in [regex]::Matches($s,'\[(\d{12,}),([\d.eE+-]+)')){ Put ([double]$m.Groups[1].Value/1000) $k $mt $m.Groups[2].Value } } } }
# what people pay for on Ink: app fees by kind of app
Try-Source 'Ink app fees' { $j=(Web 'https://api.llama.fi/overview/fees/Ink')|ConvertFrom-Json; $cat=@{}
  foreach($p in $j.protocols){ $x="$($p.category)"; $cat["$($p.displayName)"]=$x; $cat["$($p.name)"]=$x }
  foreach($d in $j.totalDataChartBreakdown){ $s=@{}; foreach($q in $d[1].PSObject.Properties){ $x=$cat[$q.Name]; if(!$x -or $x -eq 'Chain'){continue}
      $b=switch -regex ($x){ '^Dexs$|DEX Aggr|Trading App|Interface|Wallets'{'trading';break} '^Launchpad'{'launchpads';break} 'Lending|Yield|Curator|Allocator|CDP|RWA|Staking'{'lending';break} 'Derivatives|Options|Prediction'{'perps';break} 'Bridge'{'bridges';break} 'NFT|Nft|Gaming|Domains'{'nfts';break} default{'other'} }
      $s[$b]=[double]$s[$b]+[double]$q.Value }
    foreach($b in $s.Keys){ Put $d[0] 'ink' "fees_$b" $s[$b] } } }
$min=$epoch.AddDays($from).ToString('yyyy-MM-dd')
$l=@($map.Keys|Where-Object{$_.Substring(0,10) -ge $min}|Sort-Object|ForEach-Object{"$_,$($map[$_])"})
if($l.Count -lt 100){ throw 'Too little daily data' }
[IO.File]::WriteAllText($out,"date,chain,metric,value`n"+($l -join "`n")+"`n",(New-Object Text.UTF8Encoding($false)))
"Daily rows: $($l.Count)"
