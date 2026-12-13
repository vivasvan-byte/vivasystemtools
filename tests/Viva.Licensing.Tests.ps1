$root = Split-Path -Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'src\Modules\Viva.Common.psm1') -Force
Import-Module (Join-Path $root 'src\Modules\Viva.SystemInfo.psm1') -Force
Import-Module (Join-Path $root 'src\Modules\Viva.Licensing.psm1') -Force

Describe 'Viva.Licensing Module (Read-Only & Safe Checks)' {
    It 'maps SoftwareLicensingProduct numeric codes accurately' {
        ConvertFrom-VivaLicenseStatusCode -StatusCode 0 | Should Be 'Unlicensed'
        ConvertFrom-VivaLicenseStatusCode -StatusCode 1 | Should Be 'Licensed'
        ConvertFrom-VivaLicenseStatusCode -StatusCode 5 | Should Be 'Notification'
    }

    It 'reads Windows license status and digital license status safely' {
        $winLic = Get-VivaWindowsLicenseStatus
        $winLic.Summary | Should Not BeNullOrEmpty

        $dig = Get-VivaDigitalLicenseStatus
        $dig.Basis | Should Not BeNullOrEmpty
        $dig.Channel | Should Not BeNullOrEmpty
        $dig.EntitlementState | Should Not BeNullOrEmpty
    }

    It 'does not treat Retail activation alone as confirmed digital entitlement' {
        $retailOnly = Resolve-VivaDigitalLicenseAssessment -IsLicensed $true -Channel 'Retail' -Oa3Present $false -LicenseStatusText 'Licensed'
        $retailOnly.DigitalLicenseDetected | Should Be $false
        $retailOnly.EntitlementState | Should Match 'Unconfirmed'

        $oemDm = Resolve-VivaDigitalLicenseAssessment -IsLicensed $true -Channel 'OEM:DM' -Oa3Present $false -LicenseStatusText 'Licensed'
        $oemDm.DigitalLicenseDetected | Should Be $true

        $oa3Licensed = Resolve-VivaDigitalLicenseAssessment -IsLicensed $true -Channel 'Retail' -Oa3Present $true -LicenseStatusText 'Licensed'
        $oa3Licensed.DigitalLicenseDetected | Should Be $true
    }

    It 'checks Office installation and licensing status without failing when absent' {
        $off = Get-VivaOfficeLicenseStatus
        $off.OfficeInfo | Should Not BeNullOrEmpty
        $off.Summary | Should Not BeNullOrEmpty
    }

    It 'provides clear explanations for known Microsoft activation error codes' {
        $e1 = Get-VivaActivationErrorInfo -ErrorCode '0xC004F074'
        $e1.Known | Should Be $true
        $e1.Summary | Should Match 'Key Management Service'

        $e2 = Get-VivaActivationErrorInfo -ErrorCode '803F7001'
        $e2.Known | Should Be $true
        $e2.Code | Should Be '0X803F7001'
    }

    It 'runs activation diagnostics safely in read-only mode' {
        $diag = Invoke-VivaActivationTroubleshoot -SkipNetworkCheck
        $diag.Services.Count | Should Be 3
        $diag.Recommendations.Count | Should BeGreaterThan 0
    }

    It 'rejects invalid product keys and invalid KMS hosts before attempting elevation or execution' {
        $badKey = Install-VivaGenuineProductKey -ProductKey 'BAD-KEY' -Target 'Windows' -Force
        $badKey.Success | Should Be $false

        $badKms = Set-VivaKmsServer -KmsHost 'bad host;calc' -Port 1688 -Force
        $badKms.Success | Should Be $false
    }
}
