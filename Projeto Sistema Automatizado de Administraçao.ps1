# Configurações Iniciais e Caminhos
$CaminhoBase = "C:\AdminSystem"
$CaminhoLog = "$CaminhoBase\Logs\Relatorio_$(Get-Date -Format 'yyyyMMdd').log"

# Criar estrutura de pastas
@("$CaminhoBase\Logs", "$CaminhoBase\Backups", "$CaminhoBase\VMs", "$CaminhoBase\Reports") | ForEach-Object {
    if (!(Test-Path $_)) { New-Item -ItemType Directory -Path $_ -Force | Out-Null }
}

#Funções de Utilização

function Escrever-Log {
    param($Mensagem)
    $Data = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "[$Data] $Mensagem" | Out-File -FilePath $CaminhoLog -Append
}

#1. Gestão de Processos e Segurança

function Gestao-Processos {
    Write-Host " Monitorização: Processos de Maior Impacto (CPU) " -ForegroundColor Cyan
    $procs = Get-Process | Sort-Object CPU -Descending | Select-Object -First 10
    $procs | Select-Object Id, ProcessName, @{N='CPU(s)';E={$_.CPU}}, @{N='RAM(MB)';E={[math]::Round($_.WorkingSet/1MB,2)}} | Format-Table
}

function Procurar-ProcessosSuspeitos {
    Write-Host "`n Análise de Segurança: Processos Suspeitos " -ForegroundColor Yellow
    $Suspeitos = Get-Process | Where-Object { ($_.Path -like "*\Temp\*") -or ($_.Path -like "*\AppData\Local\Temp\*") }
    if ($Suspeitos) { 
        Write-Host "[!] ALERTA: Foram encontrados $($Suspeitos.Count) processos em pastas temporárias!" -ForegroundColor Red
        $Suspeitos | Select-Object Name, Id, Path | Format-Table
        $decisao = Read-Host "Deseja encerrar estes processos suspeitos agora? (s/n)"
        if ($decisao -eq 's') { $Suspeitos | Stop-Process -Force; Escrever-Log "SEGURANÇA: Processos suspeitos terminados." }
    } else { Write-Host "Nenhum processo suspeito detetado." -ForegroundColor Green }
}

#2. Saúde e Recursos
function Ver-SaudeDoSistema {
    # Obter dados de RAM Total e Livre
    $OS = Get-CimInstance Win32_OperatingSystem
    $RAMTotal = [Math]::Round($OS.TotalVisibleMemorySize / 1KB / 1024, 2)
    $RAMLivre = [Math]::Round($OS.FreePhysicalMemory / 1KB / 1024, 2)
    $RAMEmUso = [Math]::Round($RAMTotal - $RAMLivre, 2)
    
    # Uso de CPU Total
    $CPULoad = (Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average

    Write-Host " Estado Geral dos Recursos: $(Get-Date) " -ForegroundColor Yellow
    
    # Exibição de CPU Total
    Write-Host "`n[Processador]" -ForegroundColor Cyan
    Write-Host "Uso Total de CPU: $CPULoad %" -ForegroundColor White

    # Exibição de RAM
    Write-Host "`n[Memória RAM]" -ForegroundColor Cyan
    Write-Host "Uso Atual: $RAMEmUso GB" -ForegroundColor White
    Write-Host "Total do Sistema: $RAMTotal GB" -ForegroundColor Gray
    
    Write-Host "`n[Ranking de Uso de CPU por Processo]" -ForegroundColor Cyan
    $UsoCPU = Get-Counter '\Process(*)\% Processor Time' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty CounterSamples | Where-Object { $_.InstanceName -notmatch "Idle|_Total|system" } | Sort-Object CookedValue -Descending | Select-Object -First 5
    foreach ($item in $UsoCPU) { 
        Write-Host "Programa $($item.InstanceName) usa: $([Math]::Round($item.CookedValue, 2))%" 
    }

    Write-Host "`n[Ranking de Consumo RAM por Processo]" -ForegroundColor Cyan
    Get-Process | Sort-Object WorkingSet -Descending | Select-Object -First 5 | ForEach-Object { 
        # Mantive os processos individuais em MB por serem valores menores, 
        # mas se preferires em GB também se muda num instante.
        Write-Host "Programa $($_.Name) ocupa: $([Math]::Round($_.WorkingSet / 1MB, 2)) MB" 
    }
}

#3.Segurança, Rede e Auditoria

function Ver-SegurancaERede {
    Clear-Host
    $oldProgressPreference = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'

    Write-Host "================================================" -ForegroundColor Cyan
    Write-Host "        AUDITORIA DE ACESSOS E REDE             " -ForegroundColor White -BackgroundColor DarkCyan
    Write-Host "================================================" -ForegroundColor Cyan

    Write-Host "`n Auditoria de Acessos (Logons com Sucesso) " -ForegroundColor Yellow
    $Logons = Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4624} -MaxEvents 5 -ErrorAction SilentlyContinue
    if ($Logons) { $Logons | Select-Object TimeCreated, @{N="Utilizador"; E={$_.Properties[5].Value}} | Format-Table }

    Write-Host " Alertas de Segurança (Falhas de Login 24h) " -ForegroundColor Red
    $Falhas = Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4625; StartTime=(Get-Date).AddDays(-1)} -ErrorAction SilentlyContinue
    if ($Falhas) { Write-Host "CUIDADO: $($Falhas.Count) tentativas falhadas!" }

    Write-Host "`n Teste de Conectividade " -ForegroundColor Cyan
    $Ligado = Test-Connection -ComputerName 8.8.8.8 -Count 1 -Quiet -ErrorAction SilentlyContinue
    if ($Ligado) { Write-Host "Internet: [ OK ]" -ForegroundColor Green } else { Write-Host "Internet: [ FALHOU ]" -ForegroundColor Red }

    Write-Host "`nPortas Locais em Escuta " -ForegroundColor Cyan
    Get-NetTCPConnection -State Listen | Select-Object LocalPort, OwningProcess | Sort-Object LocalPort | Format-Table

    $ProgressPreference = $oldProgressPreference
}

#4.Gestão de Utilizadores, Grupos e ACL

function Gestao-Utilizadores-Completa {
    do {
        Clear-Host
        Write-Host "================================================" -ForegroundColor Cyan
        Write-Host "        GESTÃO DE UTILIZADORES E PERMISSÕES     " -ForegroundColor White -BackgroundColor DarkCyan
        Write-Host "================================================" -ForegroundColor Cyan
        Write-Host "[1] Criar Utilizador       [2] Remover Utilizador"
        Write-Host "[3] Criar Grupo            [4] Remover Grupo"
        Write-Host "[5] Add User a Grupo       [6] Remover User de Grupo"
        Write-Host "[7] Listar Users/Grupos    [8] Dar Permissão Total (ACL)"
        Write-Host "[9] Ver Permissões de User [10] Remover Permissões de User"
        Write-Host "[0] Voltar ao Menu Principal"
        
        $op = Read-Host "`nSelecione uma tarefa"
        switch ($op) {
            "1" { $n = Read-Host "Nome"; $p = Read-Host "Pass" -AsSecureString; New-LocalUser -Name $n -Password $p; Pause }
            "2" { $n = Read-Host "Nome"; Remove-LocalUser -Name $n -Confirm; Pause }
            "3" { $g = Read-Host "Grupo"; New-LocalGroup -Name $g; Pause }
            "4" { $g = Read-Host "Grupo"; Remove-LocalGroup -Name $g -Confirm; Pause }
            "5" { $u = Read-Host "User"; $g = Read-Host "Grupo"; Add-LocalGroupMember -Group $g -Member $u; Pause }
            "6" { $u = Read-Host "User"; $g = Read-Host "Grupo"; Remove-LocalGroupMember -Group $g -Member $u -Confirm; Pause }
            "7" {
                foreach ($grp in Get-LocalGroup) {
                    Write-Host "Grupo: $($grp.Name)" -ForegroundColor Cyan
                    Get-LocalGroupMember -Group $grp.Name -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "  -> $($_.Name)" }
                }
                Get-LocalUser | ft Name, Enabled, LastLogon; Pause
            }
            "8" {
                $u = Read-Host "User para Controlo Total"
                $acl = Get-Acl "$CaminhoBase\Logs"
                $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($u,"FullControl","Allow")
                $acl.SetAccessRule($rule); Set-Acl "$CaminhoBase\Logs" $acl; Pause
            }
            "9" {
                $u = Read-Host "User"; $acl = Get-Acl "$CaminhoBase\Logs"
                $acl.Access | Where { $_.IdentityReference -like "*$u*" } | ft IdentityReference, FileSystemRights; Pause
            }
            "10" {
                $u = Read-Host "User"; $acl = Get-Acl "$CaminhoBase\Logs"
                $regras = $acl.Access | Where { $_.IdentityReference -like "*$u*" }
                foreach ($r in $regras) { $acl.RemoveAccessRule($r) }
                Set-Acl "$CaminhoBase\Logs" $acl; Pause
            }
        }
    } while ($op -ne "0")
}

#5.Serviços

function Gestao-Servicos-Avancada {
    do {
        Clear-Host
        Write-Host "================================================" -ForegroundColor Yellow
        Write-Host "               GESTÃO DE SERVIÇOS               " -ForegroundColor Black -BackgroundColor Yellow
        Write-Host "================================================" -ForegroundColor Yellow
        Write-Host "[1] Monitorizar Serviços Críticos"
        Write-Host "[2] Listar Todos (GridView)"
        Write-Host "[3] Iniciar/Parar Manual"
        Write-Host "[0] Voltar"
        
        $opServ = Read-Host "`nOpção"
        switch ($opServ) {
            "1" {
                $Críticos = @("LanmanServer", "Spooler", "TermService", "W32Time", "Dnscache")
                foreach ($nome in $Críticos) {
                    $s = Get-Service -Name $nome -ErrorAction SilentlyContinue
                    if ($null -eq $s) { Write-Host "[-] ${nome}: Não instalado." -ForegroundColor Gray; continue }
                    if ($s.Status -ne 'Running') {
                        Write-Host "[!] ALERTA: ${nome} parado. A recuperar..." -ForegroundColor Red
                        Start-Service $nome; Escrever-Log "SERVIÇOS: ${nome} reiniciado."
                        Write-Host "[+] ${nome} recuperado!" -ForegroundColor Green
                    } else { Write-Host "[OK] ${nome}: Em execução." -ForegroundColor Green }
                }
                Pause
            }
            "2" { Get-Service | Select Name, Status | Out-GridView; Pause }
            "3" { $n = Read-Host "Serviço"; $a = Read-Host "[I]niciar ou [P]arar"; if($a -eq 'I'){Start-Service $n}else{Stop-Service $n -Force}; Pause }
        }
    } while ($opServ -ne "0")
}

#6. Gestão de Ficheiros e Discos

function Gestao-Discos-Resumo {
    Write-Host " Resumo de Armazenamento " -ForegroundColor Cyan
    Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
        Write-Host "Disco $($_.DeviceID): $([Math]::Round($_.FreeSpace / 1GB, 2)) GB livres de $([Math]::Round($_.Size / 1GB, 2)) GB totais"
    }
}

function Gestao-Ficheiros-Pesados {
    Write-Host "`n Ranking de Ficheiros Mais Pesados (C:\) " -ForegroundColor Yellow
    Write-Host "(A processar, por favor aguarde...)" -ForegroundColor Gray
    Get-ChildItem -Path "C:\" -File -Recurse -ErrorAction SilentlyContinue | 
        Sort-Object Length -Descending | 
        Select-Object Name, @{Name="Tamanho(MB)"; Expression={[Math]::Round($_.Length / 1MB, 2)}}, @{Name="Caminho"; Expression={$_.FullName}} -First 5 | 
        Format-Table -AutoSize
}

#7. Planos de Backup

function Menu-Backup-Completo {
    do {
        Clear-Host
        Write-Host " [7] Planos de Backup e Recuperação " -ForegroundColor Green
        Write-Host "[1] Backup dos Logs (Incremental)"
        Write-Host "[2] Backup de Configurações do Sistema"
        Write-Host "[3] Listar Backups Existentes"
        Write-Host "[4] Restaurar Último Backup"
        Write-Host "[0] Voltar"
        $opcaoBackup = Read-Host "`nSelecione uma opção de backup"
        switch ($opcaoBackup) {
            "1" {
                $Dest = "$CaminhoBase\Backups\Logs_$(Get-Date -Format 'yyyyMMdd_HHmm').zip"
                Compress-Archive -Path "$CaminhoBase\Logs" -DestinationPath $Dest -Force
                Write-Host "Backup de logs concluído: $Dest" -ForegroundColor Green; Pause
            }
            "2" {
                $Dest = "$CaminhoBase\Backups\Config_$(Get-Date -Format 'yyyyMMdd').zip"
                Compress-Archive -Path $CaminhoBase -DestinationPath $Dest -Update
                Write-Host "Backup de sistema concluído!" -ForegroundColor Green; Pause
            }
            "3" {
                Get-ChildItem "$CaminhoBase\Backups\*.zip" | Select-Object Name, LastWriteTime, @{N="Tamanho(MB)";E={$_.Length/1MB}} | ft; Pause
            }
            "4" {
                $Ultimo = Get-ChildItem "$CaminhoBase\Backups\*.zip" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                if ($Ultimo) {
                    Expand-Archive -Path $Ultimo.FullName -DestinationPath "$CaminhoBase\Logs" -Force
                    Write-Host "Restauro de $($Ultimo.Name) efetuado!" -ForegroundColor Green
                } else { Write-Host "Nenhum backup encontrado." -ForegroundColor Red }; Pause
            }
        }
    } while ($opcaoBackup -ne "0")
}

#8. Virtualização e Docker

function Menu-Virtualizacao-Docker {
    do {
        Clear-Host
        Write-Host " [8] Gestão de Virtualização e Docker " -ForegroundColor Cyan
        Write-Host "[1] Criar Nova VM (Hyper-V)"
        Write-Host "[2] Criar Snapshot"
        Write-Host "[3] Listar VMs"
        Write-Host "[4] Docker: Deploy Nginx"
        Write-Host "[5] Docker: Listar Contentores"
        Write-Host "[0] Voltar"
        $opcaoVD = Read-Host "`nOpção"
        switch ($opcaoVD) {
            "1" {
                if (Get-Command "New-VM" -ErrorAction SilentlyContinue) {
                    $nomeNewVM = Read-Host "Nome da VM"
                    New-VM -Name $nomeNewVM -MemoryStartupBytes 1GB -NewVHDPath "$CaminhoBase\VMs\$nomeNewVM.vhdx" -NewVHDSizeBytes 10GB
                    Write-Host "VM criada." -ForegroundColor Green
                } else { Write-Host "[!] ERRO: O módulo Hyper-V não está instalado." -ForegroundColor Red }
                Pause
            }
            "4" {
                if (Get-Command "docker" -ErrorAction SilentlyContinue) {
                    Write-Host "A iniciar contentor..." -ForegroundColor Cyan
                    docker run -d --name WebServer-$(Get-Random) -p 8080:80 nginx
                } else { Write-Host "[!] ERRO: Docker não encontrado." -ForegroundColor Red }
                Pause
            }
            "5" {
                if (Get-Command "docker" -ErrorAction SilentlyContinue) { docker ps } 
                else { Write-Host "[!] ERRO: Docker não instalado." -ForegroundColor Red }
                Pause
            }
        }
    } while ($opcaoVD -ne "0")
}

#Interface Principal

function Mostrar-Menu {
    Clear-Host
    Write-Host "================================================" -ForegroundColor Magenta
    Write-Host "        SISTEMA DE ADMINISTRAÇÃO SERVIDOR       " -ForegroundColor White -BackgroundColor DarkMagenta
    Write-Host "================================================" -ForegroundColor Magenta
    Write-Host "1. Informações do Sistema"
    Write-Host "2. Gestão de Processos e Suspeitos"
    Write-Host "3. Segurança, Rede e Auditoria"
    Write-Host "4. Gestão de Utilizadores, Grupos e ACL"
    Write-Host "5. Gestão de Serviços"
    Write-Host "6. Gestão de Ficheiros Grandes"
    Write-Host "7. Planos de Backup"
    Write-Host "8. Virtualização e Docker"
    Write-Host "9. Relatório de Logs"
    Write-Host "0. Sair"
}

# CICLO PRINCIPAL DO PROGRAMA
do {
    Mostrar-Menu
    $opcao = Read-Host "`nEscolha uma opção"
    switch ($opcao) {
        "1" { Clear-Host; Ver-SaudeDoSistema; Gestao-Discos-Resumo; Pause }
        "2" { Clear-Host; Gestao-Processos; Procurar-ProcessosSuspeitos; Pause }
        "3" { Ver-SegurancaERede; Pause }
        "4" { Gestao-Utilizadores-Completa }
        "5" { Gestao-Servicos-Avancada }
        "6" { Clear-Host; Gestao-Discos-Resumo; Gestao-Ficheiros-Pesados; Pause }
        "7" { Menu-Backup-Completo }
        "8" { Menu-Virtualizacao-Docker }
        "9" { if (Test-Path $CaminhoLog) { notepad.exe $CaminhoLog } else { Write-Host "Sem logs." }; Pause }
    }
} while ($opcao -ne "0")