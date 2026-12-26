//! The 128-bit VEX forms of SSE instructions when the function's subtarget has AVX (Python's
//! `x86/vex.py` `select_vex`): run at the end of selection, so that three-address operations
//! expose their independent destination to the allocator.
use super::{Result, Selector};
use crate::ir::OperationId;
use crate::mir::OperationProperties;
use crate::x86::builder::MachineBuilder;
use crate::x86::features::FeatureAVX;
use crate::x86::instructions::*;
use crate::x86::operands::PropValue;
use crate::x86::registers::CLS_VR128;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum VexForm {
    SameInputs(Opcode),
    IntConversion(Opcode),
    FpUnary(Opcode),
}

// Expand the tables in lookup order. Keep the linear lists for the exhaustive test.
macro_rules! vex_forms {
    ($($table:ident => $kind:ident [$(($from:ident, $to:ident),)*])*) => {
        $(
            #[cfg(test)]
            const $table: &[(Opcode, Opcode)] = &[$(($from, $to)),*];
        )*

        fn vex_form(opcode: Opcode) -> Option<VexForm> {
            match opcode {
                $($($from => Some(VexForm::$kind($to)),)*)*
                _ => None,
            }
        }
    };
}

vex_forms! {
VEX_SAME_INPUTS => SameInputs [
    (ADDPDrm, VADDPDrm),
    (ADDPDrr, VADDPDrr),
    (ADDPSrm, VADDPSrm),
    (ADDPSrr, VADDPSrr),
    (ADDSDrm, VADDSDrm),
    (ADDSDrr, VADDSDrr),
    (ADDSSrm, VADDSSrm),
    (ADDSSrr, VADDSSrr),
    (ANDNPSrm, VANDNPSrm),
    (ANDNPSrr, VANDNPSrr),
    (ANDPSrm, VANDPSrm),
    (ANDPSrr, VANDPSrr),
    (BLENDPDrmi, VBLENDPDrmi),
    (BLENDPDrri, VBLENDPDrri),
    (BLENDPSrmi, VBLENDPSrmi),
    (BLENDPSrri, VBLENDPSrri),
    (CMPPDrri, VCMPPDrri),
    (CMPPSrri, VCMPPSrri),
    (CMPSDrri, VCMPSDrri),
    (CMPSSrri, VCMPSSrri),
    (CVTDQ2PDrr, VCVTDQ2PDrr),
    (CVTDQ2PSrr, VCVTDQ2PSrr),
    (CVTPD2PSrr, VCVTPD2PSrr),
    (CVTPS2DQrr, VCVTPS2DQrr),
    (PALIGNRrmi, VPALIGNRrmi),
    (PALIGNRrri, VPALIGNRrri),
    (PBLENDWrmi, VPBLENDWrmi),
    (PSHUFDmi, VPSHUFDmi),
    (PSHUFHWmi, VPSHUFHWmi),
    (PSHUFLWmi, VPSHUFLWmi),
    (PUNPCKHBWrm, VPUNPCKHBWrm),
    (PUNPCKHDQrm, VPUNPCKHDQrm),
    (PUNPCKHQDQrm, VPUNPCKHQDQrm),
    (PUNPCKHWDrm, VPUNPCKHWDrm),
    (PUNPCKLBWrm, VPUNPCKLBWrm),
    (PUNPCKLQDQrm, VPUNPCKLQDQrm),
    (PUNPCKLWDrm, VPUNPCKLWDrm),
    (SHUFPDrmi, VSHUFPDrmi),
    (SHUFPSrmi, VSHUFPSrmi),
    (UNPCKHPDrm, VUNPCKHPDrm),
    (UNPCKHPDrr, VUNPCKHPDrr),
    (UNPCKHPSrm, VUNPCKHPSrm),
    (UNPCKHPSrr, VUNPCKHPSrr),
    (UNPCKLPDrm, VUNPCKLPDrm),
    (UNPCKLPDrr, VUNPCKLPDrr),
    (UNPCKLPSrm, VUNPCKLPSrm),
    (UNPCKLPSrr, VUNPCKLPSrr),
    // The target intrinsics of `x86/simd_intrinsics.rs`.
    (CVTPS2DQrm, VCVTPS2DQrm),
    (CVTTPS2DQrm, VCVTTPS2DQrm),
    (CVTPD2DQrm, VCVTPD2DQrm),
    (CVTTPD2DQrm, VCVTTPD2DQrm),
    (CVTPD2PSrm, VCVTPD2PSrm),
    (RCPPSm, VRCPPSm),
    (RSQRTPSm, VRSQRTPSm),
    (PHMINPOSUWrm, VPHMINPOSUWrm),
    (RCPPSr, VRCPPSr),
    (RSQRTPSr, VRSQRTPSr),
    (RCPSSr_Int, VRCPSSr_Int),
    (RSQRTSSr_Int, VRSQRTSSr_Int),
    (CVTPD2DQrr, VCVTPD2DQrr),
    (PHMINPOSUWrr, VPHMINPOSUWrr),
    (CVTSD2SSrr_Int, VCVTSD2SSrr_Int),
    (MAXSSrr_Int, VMAXSSrr_Int),
    (MINSSrr_Int, VMINSSrr_Int),
    (MAXSDrr_Int, VMAXSDrr_Int),
    (MINSDrr_Int, VMINSDrr_Int),
    (ADDSUBPSrr, VADDSUBPSrr),
    (ADDSUBPDrr, VADDSUBPDrr),
    (ROUNDSSri_Int, VROUNDSSri_Int),
    (ROUNDSDri_Int, VROUNDSDri_Int),
    (DPPSrri, VDPPSrri),
    (DPPDrri, VDPPDrri),
    (MPSADBWrri, VMPSADBWrri),
    (CMPSSrri_Int, VCMPSSrri_Int),
    (CMPSDrri_Int, VCMPSDrri_Int),
    (CVTSS2SIrr_Int, VCVTSS2SIrr_Int),
    (CVTSS2SI64rr_Int, VCVTSS2SI64rr_Int),
    (CVTSD2SIrr_Int, VCVTSD2SIrr_Int),
    (CVTSD2SI64rr_Int, VCVTSD2SI64rr_Int),
    (CVTTSS2SIrr_Int, VCVTTSS2SIrr_Int),
    (CVTTSS2SI64rr_Int, VCVTTSS2SI64rr_Int),
    (CVTTSD2SIrr_Int, VCVTTSD2SIrr_Int),
    (CVTTSD2SI64rr_Int, VCVTTSD2SI64rr_Int),
    (CVTPS2PDrr, VCVTPS2PDrr),
    (CVTTPD2DQrr, VCVTTPD2DQrr),
    (CVTTPS2DQrr, VCVTTPS2DQrr),
    (CVTTSD2SI64rr, VCVTTSD2SI64rr),
    (CVTTSD2SIrr, VCVTTSD2SIrr),
    (CVTTSS2SI64rr, VCVTTSS2SI64rr),
    (CVTTSS2SIrr, VCVTTSS2SIrr),
    (DIVPDrm, VDIVPDrm),
    (DIVPDrr, VDIVPDrr),
    (DIVPSrm, VDIVPSrm),
    (DIVPSrr, VDIVPSrr),
    (DIVSDrm, VDIVSDrm),
    (DIVSDrr, VDIVSDrr),
    (DIVSSrm, VDIVSSrm),
    (DIVSSrr, VDIVSSrr),
    (MAXPDrm, VMAXPDrm),
    (MAXPDrr, VMAXPDrr),
    (MAXPSrm, VMAXPSrm),
    (MAXPSrr, VMAXPSrr),
    (MINPDrm, VMINPDrm),
    (MINPDrr, VMINPDrr),
    (MINPSrm, VMINPSrm),
    (MINPSrr, VMINPSrr),
    (EXTRACTPSmri, VEXTRACTPSmri),
    (INSERTPSrmi, VINSERTPSrmi),
    (INSERTPSrri, VINSERTPSrri),
    (MAXSDrr, VMAXSDrr),
    (MAXSSrr, VMAXSSrr),
    (MINSDrr, VMINSDrr),
    (MINSSrr, VMINSSrr),
    (MOV64toPQIrm, VMOV64toPQIrm),
    (MOV64toPQIrr, VMOV64toPQIrr),
    (MOVAPSrr, VMOVAPSrr),
    (MOVDDUPrm, VMOVDDUPrm),
    (MOVDDUPrr, VMOVDDUPrr),
    (MOVSHDUPrr, VMOVSHDUPrr),
    (MOVDI2PDIrm, VMOVDI2PDIrm),
    (MOVDI2PDIrr, VMOVDI2PDIrr),
    (MOVHPDrm, VMOVHPDrm),
    (MOVHPSmr, VMOVHPSmr),
    (MOVLPDrm, VMOVLPDrm),
    (MOVLPSmr, VMOVLPSmr),
    (MOVMSKPDrr, VMOVMSKPDrr),
    (MOVMSKPSrr, VMOVMSKPSrr),
    (MOVPDI2DImr, VMOVPDI2DImr),
    (MOVPDI2DIrr, VMOVPDI2DIrr),
    (MOVPQIto64rr, VMOVPQIto64rr),
    (MOVSDmr, VMOVSDmr),
    (MOVSDrm, VMOVSDrm),
    (MOVSDrr, VMOVSDrr),
    (MOVSSmr, VMOVSSmr),
    (MOVSSrm, VMOVSSrm),
    (MOVSSrr, VMOVSSrr),
    (MOVUPSmr, VMOVUPSmr),
    (MOVUPSrm, VMOVUPSrm),
    (MULPDrm, VMULPDrm),
    (MULPDrr, VMULPDrr),
    (MULPSrm, VMULPSrm),
    (MULPSrr, VMULPSrr),
    (MULSDrm, VMULSDrm),
    (MULSDrr, VMULSDrr),
    (MULSSrm, VMULSSrm),
    (MULSSrr, VMULSSrr),
    (ORPSrm, VORPSrm),
    (ORPSrr, VORPSrr),
    (PABSBrr, VPABSBrr),
    (PABSDrr, VPABSDrr),
    (PABSWrr, VPABSWrr),
    (PACKSSDWrr, VPACKSSDWrr),
    (PACKSSWBrr, VPACKSSWBrr),
    (PACKUSDWrr, VPACKUSDWrr),
    (PACKUSWBrr, VPACKUSWBrr),
    (PADDBrm, VPADDBrm),
    (PADDBrr, VPADDBrr),
    (PADDDrm, VPADDDrm),
    (PADDDrr, VPADDDrr),
    (PADDQrm, VPADDQrm),
    (PADDQrr, VPADDQrr),
    (PADDSBrm, VPADDSBrm),
    (PADDSBrr, VPADDSBrr),
    (PADDSWrm, VPADDSWrm),
    (PADDSWrr, VPADDSWrr),
    (PADDUSBrm, VPADDUSBrm),
    (PADDUSBrr, VPADDUSBrr),
    (PADDUSWrm, VPADDUSWrm),
    (PADDUSWrr, VPADDUSWrr),
    (PADDWrm, VPADDWrm),
    (PADDWrr, VPADDWrr),
    (PANDNrr, VPANDNrr),
    (PANDrr, VPANDrr),
    (PBLENDWrri, VPBLENDWrri),
    (PCMPEQBrm, VPCMPEQBrm),
    (PCMPEQBrr, VPCMPEQBrr),
    (PCMPEQDrm, VPCMPEQDrm),
    (PCMPEQDrr, VPCMPEQDrr),
    (PCMPEQQrm, VPCMPEQQrm),
    (PCMPEQQrr, VPCMPEQQrr),
    (PCMPEQWrm, VPCMPEQWrm),
    (PCMPEQWrr, VPCMPEQWrr),
    (PCMPGTBrm, VPCMPGTBrm),
    (PCMPGTBrr, VPCMPGTBrr),
    (PCMPGTDrm, VPCMPGTDrm),
    (PCMPGTDrr, VPCMPGTDrr),
    (PCMPGTQrm, VPCMPGTQrm),
    (PCMPGTQrr, VPCMPGTQrr),
    (PCMPGTWrm, VPCMPGTWrm),
    (PCMPGTWrr, VPCMPGTWrr),
    (PEXTRBmri, VPEXTRBmri),
    (PEXTRBrri, VPEXTRBrri),
    (PEXTRDmri, VPEXTRDmri),
    (PEXTRDrri, VPEXTRDrri),
    (PEXTRQmri, VPEXTRQmri),
    (PEXTRQrri, VPEXTRQrri),
    (PEXTRWmri, VPEXTRWmri),
    (PEXTRWrri, VPEXTRWrri),
    (PINSRBrmi, VPINSRBrmi),
    (PINSRBrri, VPINSRBrri),
    (PINSRDrmi, VPINSRDrmi),
    (PINSRDrri, VPINSRDrri),
    (PINSRQrmi, VPINSRQrmi),
    (PINSRQrri, VPINSRQrri),
    (PINSRWrmi, VPINSRWrmi),
    (PINSRWrri, VPINSRWrri),
    (PMADDUBSWrm, VPMADDUBSWrm),
    (PMADDWDrm, VPMADDWDrm),
    (PMADDUBSWrr, VPMADDUBSWrr),
    (PMADDWDrr, VPMADDWDrr),
    (PMAXSBrm, VPMAXSBrm),
    (PMAXSBrr, VPMAXSBrr),
    (PMAXSDrm, VPMAXSDrm),
    (PMAXSDrr, VPMAXSDrr),
    (PMAXSWrm, VPMAXSWrm),
    (PMAXSWrr, VPMAXSWrr),
    (PMAXUBrm, VPMAXUBrm),
    (PMAXUBrr, VPMAXUBrr),
    (PMAXUDrm, VPMAXUDrm),
    (PMAXUDrr, VPMAXUDrr),
    (PMAXUWrm, VPMAXUWrm),
    (PMAXUWrr, VPMAXUWrr),
    (PMINSBrm, VPMINSBrm),
    (PMINSBrr, VPMINSBrr),
    (PMINSDrm, VPMINSDrm),
    (PMINSDrr, VPMINSDrr),
    (PMINSWrm, VPMINSWrm),
    (PMINSWrr, VPMINSWrr),
    (PMINUBrm, VPMINUBrm),
    (PMINUBrr, VPMINUBrr),
    (PMINUDrm, VPMINUDrm),
    (PMINUDrr, VPMINUDrr),
    (PMINUWrm, VPMINUWrm),
    (PMINUWrr, VPMINUWrr),
    (PMOVMSKBrr, VPMOVMSKBrr),
    (PMOVSXBDrm, VPMOVSXBDrm),
    (PMOVSXBDrr, VPMOVSXBDrr),
    (PMOVSXBQrm, VPMOVSXBQrm),
    (PMOVSXBQrr, VPMOVSXBQrr),
    (PMOVSXBWrm, VPMOVSXBWrm),
    (PMOVSXBWrr, VPMOVSXBWrr),
    (PMOVSXDQrm, VPMOVSXDQrm),
    (PMOVSXDQrr, VPMOVSXDQrr),
    (PMOVSXWDrm, VPMOVSXWDrm),
    (PMOVSXWDrr, VPMOVSXWDrr),
    (PMOVSXWQrm, VPMOVSXWQrm),
    (PMOVSXWQrr, VPMOVSXWQrr),
    (PMOVZXBDrm, VPMOVZXBDrm),
    (PMOVZXBDrr, VPMOVZXBDrr),
    (PMOVZXBQrm, VPMOVZXBQrm),
    (PMOVZXBQrr, VPMOVZXBQrr),
    (PMOVZXBWrm, VPMOVZXBWrm),
    (PMOVZXBWrr, VPMOVZXBWrr),
    (PMOVZXDQrm, VPMOVZXDQrm),
    (PMOVZXDQrr, VPMOVZXDQrr),
    (PMOVZXWDrm, VPMOVZXWDrm),
    (PMOVZXWDrr, VPMOVZXWDrr),
    (PMOVZXWQrm, VPMOVZXWQrm),
    (PMOVZXWQrr, VPMOVZXWQrr),
    (PMULDQrm, VPMULDQrm),
    (PMULDQrr, VPMULDQrr),
    (PMULHUWrm, VPMULHUWrm),
    (PMULHUWrr, VPMULHUWrr),
    (PMULHWrm, VPMULHWrm),
    (PMULHWrr, VPMULHWrr),
    (PMULLDrm, VPMULLDrm),
    (PMULLDrr, VPMULLDrr),
    (PMULLWrm, VPMULLWrm),
    (PMULLWrr, VPMULLWrr),
    (PMULUDQrm, VPMULUDQrm),
    (PMULUDQrr, VPMULUDQrr),
    (PORrr, VPORrr),
    (PSADBWrr, VPSADBWrr),
    (PSHUFBrr, VPSHUFBrr),
    (PSHUFBrm, VPSHUFBrm),
    (PCLMULQDQrri, VPCLMULQDQrri),
    (PCLMULQDQrmi, VPCLMULQDQrmi),
    (AESENCrr, VAESENCrr),
    (AESENCrm, VAESENCrm),
    (AESENCLASTrr, VAESENCLASTrr),
    (AESENCLASTrm, VAESENCLASTrm),
    (AESDECrr, VAESDECrr),
    (AESDECrm, VAESDECrm),
    (AESDECLASTrr, VAESDECLASTrr),
    (AESDECLASTrm, VAESDECLASTrm),
    (AESIMCrr, VAESIMCrr),
    (AESIMCrm, VAESIMCrm),
    (AESKEYGENASSISTrri, VAESKEYGENASSISTrri),
    (AESKEYGENASSISTrmi, VAESKEYGENASSISTrmi),
    (PSHUFDri, VPSHUFDri),
    (PSHUFHWri, VPSHUFHWri),
    (PSHUFLWri, VPSHUFLWri),
    (PSLLDQri, VPSLLDQri),
    (PSLLDri, VPSLLDri),
    (PSLLQri, VPSLLQri),
    (PSLLWri, VPSLLWri),
    (PSRADri, VPSRADri),
    (PSRAWri, VPSRAWri),
    (PSRLDQri, VPSRLDQri),
    (PSRLDri, VPSRLDri),
    (PSRLQri, VPSRLQri),
    (PSRLWri, VPSRLWri),
    (PSUBBrm, VPSUBBrm),
    (PSUBBrr, VPSUBBrr),
    (PSUBDrm, VPSUBDrm),
    (PSUBDrr, VPSUBDrr),
    (PSUBQrm, VPSUBQrm),
    (PSUBQrr, VPSUBQrr),
    (PSUBSBrm, VPSUBSBrm),
    (PSUBSBrr, VPSUBSBrr),
    (PSUBSWrm, VPSUBSWrm),
    (PSUBSWrr, VPSUBSWrr),
    (PSUBUSBrm, VPSUBUSBrm),
    (PSUBUSBrr, VPSUBUSBrr),
    (PSUBUSWrm, VPSUBUSWrm),
    (PSUBUSWrr, VPSUBUSWrr),
    (PSUBWrm, VPSUBWrm),
    (PSUBWrr, VPSUBWrr),
    (PTESTrr, VPTESTrr),
    (PUNPCKHBWrr, VPUNPCKHBWrr),
    (PUNPCKHDQrr, VPUNPCKHDQrr),
    (PUNPCKHQDQrr, VPUNPCKHQDQrr),
    (PUNPCKHWDrr, VPUNPCKHWDrr),
    (PUNPCKLBWrr, VPUNPCKLBWrr),
    (PUNPCKLDQrm, VPUNPCKLDQrm),
    (PUNPCKLDQrr, VPUNPCKLDQrr),
    (PUNPCKLQDQrr, VPUNPCKLQDQrr),
    (PUNPCKLWDrr, VPUNPCKLWDrr),
    (PXORrr, VPXORrr),
    (ROUNDPDmi, VROUNDPDmi),
    (ROUNDPDri, VROUNDPDri),
    (ROUNDPSmi, VROUNDPSmi),
    (ROUNDPSri, VROUNDPSri),
    (SHUFPDrri, VSHUFPDrri),
    (SHUFPSrri, VSHUFPSrri),
    (SQRTPDr, VSQRTPDr),
    (SQRTPSr, VSQRTPSr),
    (SUBPDrm, VSUBPDrm),
    (SUBPDrr, VSUBPDrr),
    (SUBPSrm, VSUBPSrm),
    (SUBPSrr, VSUBPSrr),
    (SUBSDrm, VSUBSDrm),
    (SUBSDrr, VSUBSDrr),
    (SUBSSrm, VSUBSSrm),
    (SUBSSrr, VSUBSSrr),
    (UCOMISDrm, VUCOMISDrm),
    (UCOMISDrr, VUCOMISDrr),
    (UCOMISSrm, VUCOMISSrm),
    (UCOMISSrr, VUCOMISSrr),
    (XORPSrm, VXORPSrm),
    (XORPSrr, VXORPSrr),
    // The target intrinsics of `select/simd.rs`.
    (PSLLWrr, VPSLLWrr),
    (PSLLDrr, VPSLLDrr),
    (PSLLQrr, VPSLLQrr),
    (PSRLWrr, VPSRLWrr),
    (PSRLDrr, VPSRLDrr),
    (PSRLQrr, VPSRLQrr),
    (PSRAWrr, VPSRAWrr),
    (PSRADrr, VPSRADrr),
    (PMULHRSWrr, VPMULHRSWrr),
    (PMULHRSWrm, VPMULHRSWrm),
    (PAVGBrr, VPAVGBrr),
    (PAVGBrm, VPAVGBrm),
    (PAVGWrr, VPAVGWrr),
    (PAVGWrm, VPAVGWrm),
    (PSIGNBrr, VPSIGNBrr),
    (PSIGNBrm, VPSIGNBrm),
    (PSIGNWrr, VPSIGNWrr),
    (PSIGNWrm, VPSIGNWrm),
    (PSIGNDrr, VPSIGNDrr),
    (PSIGNDrm, VPSIGNDrm),
    (PHADDWrr, VPHADDWrr),
    (PHADDWrm, VPHADDWrm),
    (PHADDDrr, VPHADDDrr),
    (PHADDDrm, VPHADDDrm),
    (PHADDSWrr, VPHADDSWrr),
    (PHADDSWrm, VPHADDSWrm),
    (PHSUBWrr, VPHSUBWrr),
    (PHSUBWrm, VPHSUBWrm),
    (PHSUBDrr, VPHSUBDrr),
    (PHSUBDrm, VPHSUBDrm),
    (PHSUBSWrr, VPHSUBSWrr),
    (PHSUBSWrm, VPHSUBSWrm),
    (HADDPSrr, VHADDPSrr),
    (HADDPSrm, VHADDPSrm),
    (HADDPDrr, VHADDPDrr),
    (HADDPDrm, VHADDPDrm),
    (HSUBPSrr, VHSUBPSrr),
    (HSUBPSrm, VHSUBPSrm),
    (HSUBPDrr, VHSUBPDrr),
    (HSUBPDrm, VHSUBPDrm),
    (PACKSSWBrm, VPACKSSWBrm),
    (PACKSSDWrm, VPACKSSDWrm),
    (PACKUSWBrm, VPACKUSWBrm),
    (PACKUSDWrm, VPACKUSDWrm),
    (PSADBWrm, VPSADBWrm),
]
VEX_INT_CONVERSIONS => IntConversion [
    (CVTSI2SDrr, VCVTSI2SDrr),
    (CVTSI2SSrr, VCVTSI2SSrr),
    (CVTSI642SDrr, VCVTSI642SDrr),
    (CVTSI642SSrr, VCVTSI642SSrr),
]
VEX_FP_UNARY => FpUnary [
    (CVTSD2SSrr, VCVTSD2SSrr),
    (CVTSS2SDrr, VCVTSS2SDrr),
    (ROUNDSDri, VROUNDSDri),
    (ROUNDSSri, VROUNDSSri),
    (SQRTSDr, VSQRTSDr),
    (SQRTSSr, VSQRTSSr),
]
}

#[cfg(test)]
fn lookup(table: &[(Opcode, Opcode)], opcode: Opcode) -> Option<Opcode> {
    table
        .iter()
        .find(|(from, _)| *from == opcode)
        .map(|&(_, to)| to)
}

impl Selector<'_> {
    /// Change the encoding of `operation` to `vex` with identical operand positions and modeled
    /// widths. Keeps result identities and address operand indices; the VEX result is untied.
    fn retarget(&mut self, operation: OperationId, vex: Opcode) -> Result<()> {
        let old = super::memory_opcode(self.cx, operation).ok_or("not a machine instruction")?;
        let old_layout = old.info().properties();
        let mut properties = self
            .cx
            .operation(operation)
            .properties::<OperationProperties>()
            .cloned()
            .ok_or("no properties")?;
        let values = properties.fields();
        let fields = vex
            .info()
            .properties()
            .iter()
            .map(
                |field| match old_layout.iter().position(|f| f.name == field.name) {
                    Some(position) => values[position].clone(),
                    None => PropValue::default_for(field.kind),
                },
            )
            .collect();
        properties.set_fields(fields);
        let id = crate::mir::x86_instructions::instruction_op(self.cx, vex);
        self.cx.set_properties(operation, properties);
        self.cx.set_operation_name(operation, id);
        Ok(())
    }

    /// A scalar operation with one input and result in legacy form becomes the VEX form whose
    /// first input defines upper lanes that scalar LLVM values do not observe.
    fn vex_unary(
        &mut self,
        operation: OperationId,
        vex: Opcode,
        upper: crate::ir::ValueId,
    ) -> Result<()> {
        let source = self
            .cx
            .operand(self.cx.operation(operation).operands()[0])
            .value
            .ok_or("an empty operand")?;
        // The legacy form's second operand becomes the VEX form's third.
        let immediate =
            crate::x86::extension_analysis::property(self.cx, operation, "src2").cloned();
        let inputs: Vec<&'static str> = vex
            .info()
            .operands()
            .iter()
            .filter_map(|spec| match spec {
                OperandSpec::ReadRegister { name, .. } => Some(*name),
                _ => None,
            })
            .collect();
        if inputs.len() != 2 {
            return Err("a VEX unary form reads two registers".into());
        }
        let block = self
            .cx
            .operation(operation)
            .block
            .expect("a placed instruction");
        let mut builder = MachineBuilder::new(vex, block)
            .before(operation)
            .reg(inputs[0], upper)
            .reg(inputs[1], source);
        if let Some(immediate) = immediate {
            builder = builder.value("src3", immediate);
        }
        let built = builder.build(self.cx)?;
        let old_result = self.cx.operation(operation).results()[0];
        self.cx
            .replace_uses_with(old_result, Some(built.result("dst")));
        for value in self.value_map.values_mut() {
            if *value == old_result {
                *value = built.result("dst");
            }
        }
        self.cx.invalidate_operation(operation);
        Ok(())
    }

    /// Expose AVX's untied destinations before scheduling and allocation.
    pub(super) fn select_vex(&mut self) -> Result<()> {
        if !self.policy.features.contains(FeatureAVX) {
            return Ok(());
        }
        for block in self.function.blocks(self.cx).to_vec() {
            for operation in self.cx.block(block).operations().to_vec() {
                let Some(opcode) = super::memory_opcode(self.cx, operation) else {
                    continue;
                };
                match vex_form(opcode) {
                    Some(VexForm::SameInputs(vex)) => {
                        self.retarget(operation, vex)?;
                    }
                    Some(VexForm::IntConversion(vex)) => {
                        // Each conversion reads upper lanes of its own: an uncommitted `arbitrary`
                        // right in front of it.
                        let value = crate::x86::regalloc::support::new_arbitrary(
                            self.cx,
                            block,
                            CLS_VR128,
                            Some(operation),
                        );
                        self.vex_unary(operation, vex, value)?;
                    }
                    Some(VexForm::FpUnary(vex)) => {
                        let source = self
                            .cx
                            .operand(self.cx.operation(operation).operands()[0])
                            .value
                            .ok_or("an empty operand")?;
                        self.vex_unary(operation, vex, source)?;
                    }
                    None => {}
                }
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::super::vectors::PACKED_MEMORY_FORMS;
    use super::*;

    #[test]
    fn retargeting_matches_the_ordered_tables() {
        for id in 0..=u16::MAX {
            let op = Opcode(id);
            let expected = lookup(VEX_SAME_INPUTS, op)
                .map(VexForm::SameInputs)
                .or_else(|| lookup(VEX_INT_CONVERSIONS, op).map(VexForm::IntConversion))
                .or_else(|| lookup(VEX_FP_UNARY, op).map(VexForm::FpUnary));
            assert_eq!(vex_form(op), expected, "opcode {id}");
        }
    }

    /// The packed memory forms selection folds loads into all have a VEX form. A legacy memory
    /// operand has to be aligned to 16 bytes, so that a form without one would keep a load that
    /// only AVX allows to fold (Python's `test_vex_memory_forms.py`).
    #[test]
    fn packed_memory_forms_have_vex_forms() {
        let missing: Vec<&str> = PACKED_MEMORY_FORMS
            .iter()
            .map(|&(_, memory)| memory)
            .filter(|&op| !op.name().starts_with('V') && lookup(VEX_SAME_INPUTS, op).is_none())
            .map(|op| op.name())
            .collect();
        assert!(missing.is_empty(), "{missing:?}");
    }
}
