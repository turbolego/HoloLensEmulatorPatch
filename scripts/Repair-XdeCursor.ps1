param(
    [Parameter(Mandatory = $true)][string]$SourceDirectory,
    [Parameter(Mandatory = $true)][string]$DestinationDirectory,
    [Parameter(Mandatory = $true)][string]$CecilPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell 5.1, not PowerShell Core.'
}

$source = (Resolve-Path -LiteralPath $SourceDirectory).Path.TrimEnd('\')
$destination = [IO.Path]::GetFullPath($DestinationDirectory).TrimEnd('\')
if ($destination.StartsWith($source + '\', [StringComparison]::OrdinalIgnoreCase) -or
    $destination.Equals($source, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The isolated destination must be outside the source directory.'
}
if (Test-Path -LiteralPath $destination) {
    throw 'Refusing to overwrite an existing destination.'
}

$sourceExe = Join-Path $source 'XDE.exe'
$expectedHash = '6FCCDC1FABBE36B4E376A6C94F7FCE486A3E2C668107FF6F420BD6838718214D'
if ((Get-FileHash -LiteralPath $sourceExe -Algorithm SHA256).Hash -ne $expectedHash) {
    throw 'This repair is limited to the inspected XDE 10.0.17763.134 executable.'
}
if ((Get-AuthenticodeSignature -LiteralPath $sourceExe).Status -ne 'Valid') {
    throw 'The source must have a valid Microsoft signature.'
}

Add-Type -Path (Resolve-Path -LiteralPath $CecilPath).Path
Add-Type -AssemblyName WindowsBase
$resolver = New-Object Mono.Cecil.DefaultAssemblyResolver
$resolver.AddSearchDirectory($source)
$reader = New-Object Mono.Cecil.ReaderParameters
$reader.AssemblyResolver = $resolver
$assembly = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($sourceExe, $reader)
try {
    $module = $assembly.MainModule
    $type = @($module.Types | Where-Object FullName -eq 'Microsoft.Xde.Client.DisplayControl')
    if ($type.Count -ne 1) { throw 'Expected one DisplayControl type.' }
    $method = @($type[0].Methods | Where-Object Name -eq 'UpdateCursor')
    if ($method.Count -ne 1 -or $method[0].Parameters.Count -ne 0) {
        throw 'Expected the inspected parameterless UpdateCursor method.'
    }
    $method = $method[0]
    if ($method.Body.CodeSize -ne 72 -or $method.Body.ExceptionHandlers.Count -ne 0) {
        throw 'The UpdateCursor body does not match the inspected executable.'
    }
    $originalCount = $method.Body.Instructions.Count
    $first = $method.Body.Instructions[0]
    $il = $method.Body.GetILProcessor()
    $getDispatcher = $module.ImportReference(
        [System.Windows.Threading.DispatcherObject].GetProperty('Dispatcher').GetGetMethod())
    $checkAccess = $module.ImportReference(
        [System.Windows.Threading.Dispatcher].GetMethod('CheckAccess', [Type[]]@()))
    $beginInvoke = $module.ImportReference(
        [System.Windows.Threading.Dispatcher].GetMethod(
            'BeginInvoke', [Type[]]@([Delegate], [object[]])))
    $actionConstructor = $module.ImportReference(
        [Action].GetConstructor([Type[]]@([object], [IntPtr])))

    $prefix = @(
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldarg_0)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Call, $getDispatcher)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Callvirt, $checkAccess)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Brtrue, $first)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldarg_0)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Call, $getDispatcher)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldarg_0)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldftn, $method)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Newobj, $actionConstructor)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ldc_I4_0)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Newarr, $module.TypeSystem.Object)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Callvirt, $beginInvoke)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Pop)
        $il.Create([Mono.Cecil.Cil.OpCodes]::Ret)
    )
    foreach ($instruction in $prefix) {
        $il.InsertBefore($first, $instruction)
    }
    $method.Body.MaxStackSize = [Math]::Max($method.Body.MaxStackSize, 4)
    if ($method.Body.Instructions.Count -ne $originalCount + $prefix.Count) {
        throw 'Unexpected instruction count after inserting the dispatcher guard.'
    }

    Copy-Item -LiteralPath $source -Destination $destination -Recurse
    $destinationExe = Join-Path $destination 'XDE.exe'
    $assembly.Write($destinationExe)
} finally {
    $assembly.Dispose()
    $resolver.Dispose()
}

if ((Get-FileHash -LiteralPath $sourceExe -Algorithm SHA256).Hash -ne $expectedHash) {
    throw 'The source executable changed during the repair.'
}
[pscustomobject]@{
    Source = $sourceExe
    OriginalSha256 = $expectedHash
    Patched = $destinationExe
    PatchedSha256 = (Get-FileHash -LiteralPath $destinationExe -Algorithm SHA256).Hash
    PatchedSignature = (Get-AuthenticodeSignature -LiteralPath $destinationExe).Status.ToString()
    Change = 'UpdateCursor: CheckAccess, otherwise BeginInvoke(Action(UpdateCursor)). Original cursor logic retained.'
    Security = 'No signature-verification or OS security settings changed.'
} | ConvertTo-Json
