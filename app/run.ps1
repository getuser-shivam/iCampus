param(
  [string]$BindHost = "0.0.0.0",
  [int]$Port = 43409
)

$env:HRM_BASE_URL = "http://202.70.90.7:801/"
$env:HRM_USERNAME = "315037"
$env:BIND_HOST = $BindHost
$env:PORT = "$Port"
if (-not $env:GROQ_MODEL) {
  $env:GROQ_MODEL = "openai/gpt-oss-120b"
}

if (-not $env:HRM_PASSWORD) {
  $env:HRM_PASSWORD = Read-Host "HRM password"
}

dart run bin/server.dart
