param(
    [string]$EquipmentRoot = "C:\Workspace\4dev\godot\godot-demo\assets\dnf\GhostKnight_male\equipment"
)

# 每部位的套装映射: @{Part=; SetId=; Variants=@(@{DirSuffix=; VariantName=})}
$parts = @(
    @{
        Part = "belt"; SetId = "sm_belt0000"
        Variants = @(
            @{ DirSuffix = "a"; VarName = "a" }
            @{ DirSuffix = "b"; VarName = "b" }
        )
    }
    @{
        Part = "cap"; SetId = "sm_cap0000"
        Variants = @(
            @{ DirSuffix = "c"; VarName = "c" }
        )
    }
    @{
        Part = "coat"; SetId = "sm_coat0000"
        Variants = @(
            @{ DirSuffix = "a"; VarName = "a" }
        )
    }
    @{
        Part = "face"; SetId = "sm_face0000"
        Variants = @(
            @{ DirSuffix = "b"; VarName = "b" }
        )
    }
    @{
        Part = "hair"; SetId = "sm_hair0000"
        Variants = @(
            @{ DirSuffix = "a"; VarName = "a" }
        )
    }
    @{
        Part = "neck"; SetId = "sm_neck0000"
        Variants = @(
            @{ DirSuffix = "d"; VarName = "d" }
            @{ DirSuffix = "x"; VarName = "x" }
        )
    }
    @{
        Part = "pants"; SetId = "sm_pants0000"
        Variants = @(
            @{ DirSuffix = "a"; VarName = "a" }
            @{ DirSuffix = "b"; VarName = "b" }
        )
    }
    @{
        Part = "shoes"; SetId = "sm_shoes0000"
        Variants = @(
            @{ DirSuffix = "a"; VarName = "a" }
            @{ DirSuffix = "b"; VarName = "b" }
        )
    }
)

$totalMoved = 0
$totalDeleted = 0

foreach ($partDef in $parts) {
    $partDir = Join-Path $EquipmentRoot $partDef.Part
    $setDir = Join-Path $partDir $partDef.SetId
    
    Write-Host "=== $($partDef.SetId) ===" -ForegroundColor Cyan
    
    # 1. 创建套装目录
    if (-not (Test-Path $setDir)) {
        New-Item -ItemType Directory -Path $setDir -Force | Out-Null
        Write-Host "  创建: $setDir"
    }
    
    foreach ($variant in $partDef.Variants) {
        $srcDir = Join-Path $partDir "$($partDef.SetId)$($variant.DirSuffix)"
        $v = $variant.VarName
        
        if (-not (Test-Path $srcDir)) {
            Write-Host "  跳过: $srcDir (不存在)" -ForegroundColor Yellow
            continue
        }
        
        # sprite 层: sm_part0000{v}/sprite/ → sm_part0000/{v}/
        $spriteSrc = Join-Path $srcDir "sprite"
        $spriteDst = Join-Path $setDir $v
        if (Test-Path $spriteSrc) {
            if (-not (Test-Path $spriteDst)) { New-Item -ItemType Directory -Path $spriteDst -Force | Out-Null }
            $files = Get-ChildItem -Path $spriteSrc -File
            foreach ($f in $files) {
                Move-Item -Path $f.FullName -Destination $spriteDst -Force
                $totalMoved++
            }
            Write-Host "  移动: $($files.Count) PNG → $spriteDst"
        }
        
        # sprite_coords.json → {v}_coords.json
        $coordsSrc = Join-Path $srcDir "sprite_coords.json"
        $coordsDst = Join-Path $setDir "${v}_coords.json"
        if (Test-Path $coordsSrc) {
            Copy-Item -Path $coordsSrc -Destination $coordsDst -Force
            Write-Host "  复制: coords → ${v}_coords.json"
        }
        
        # mask 层: sm_part0000{v}/mask/ → sm_part0000/{v}_mask/
        $maskSrc = Join-Path $srcDir "mask"
        $maskDst = Join-Path $setDir "${v}_mask"
        if (Test-Path $maskSrc) {
            if (-not (Test-Path $maskDst)) { New-Item -ItemType Directory -Path $maskDst -Force | Out-Null }
            $files = Get-ChildItem -Path $maskSrc -File
            foreach ($f in $files) {
                Move-Item -Path $f.FullName -Destination $maskDst -Force
                $totalMoved++
            }
            Write-Host "  移动: $($files.Count) PNG → $maskDst"
        }
        
        # mask_coords.json → {v}_mask_coords.json
        $mcoordsSrc = Join-Path $srcDir "mask_coords.json"
        $mcoordsDst = Join-Path $setDir "${v}_mask_coords.json"
        if (Test-Path $mcoordsSrc) {
            Copy-Item -Path $mcoordsSrc -Destination $mcoordsDst -Force
            Write-Host "  复制: coords → ${v}_mask_coords.json"
        }
        
        # 删除旧变体目录
        Remove-Item -Path $srcDir -Recurse -Force
        Write-Host "  删除: $srcDir" -ForegroundColor DarkYellow
        $totalDeleted++
    }
    
    Write-Host ""
}

Write-Host "=== 完成 ===" -ForegroundColor Green
Write-Host "移动文件: $totalMoved"
Write-Host "删除旧目录: $totalDeleted"
