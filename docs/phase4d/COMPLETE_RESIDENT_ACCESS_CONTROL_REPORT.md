# CAREVORA – Complete Resident Access Control Report (Phase 4D)

**Classification:** `VERIFIED` across all resident-data controllers and services.

---

## Controller-by-Controller & Service-Layer Enforcement Matrix

| Controller & Endpoints | Controller Guard | Service Guard | Verified Roles (`ADMIN`, `DOCTOR`, `CAREGIVER`, `ELDER`) | Test Evidence |
|---|---|---|---|---|
| `AiMlController` (`/trajectory/{id}`, `/ralpa-evaluation`) | `assertCanAccessResident`, `@PreAuthorize` | `ResidentAccessControlService` + active consent | `ELDER` denied `/ralpa-evaluation`; `DOCTOR`/`CAREGIVER` scoped | `Phase4BSecurityAndConsentIntegrationTest`, `Phase4DFinalSecurityIntegrationTest` |
| `AssessmentController` (`/submit`, `/resident/{id}`) | `assertCanAccessResident`, `assertActiveConsent` | `AssessmentService` | Strict opt-in + self/home/doctor assignment scoping | `EmotionalWellnessIntegrationTest`, `Phase4B/4D` |
| `SocialAuditController` & `SocialAuditDashboardController` | `@PreAuthorize`, `assertCanAccessResident`, `assertActiveConsent` | `SocialAuditService` (caregiver/doctor home & assignment scoping) | Cross-home `CAREGIVER` & unassigned `DOCTOR` -> `403` | `SocialAuditControllerTest`, `SocialAuditServiceTest`, `Phase4D` |
| `ConsentAndErasureController` (`/consents/**`, `/erasure`) | `assertCanAccessResident`, `@PreAuthorize("hasRole('ADMIN')")` | `ConsentAndErasureService` (`assertCanEraseResidentData`) | Only `ADMIN` can erase; self/assigned staff manage consents | `Phase4BSecurityAndConsentIntegrationTest`, `Phase4D` |
| `ResidentController` (`/api/residents`, `/{id}`) | `assertCanAccessResident` | `ResidentService` (`filterAccessibleResidents`) | `DOCTOR` & `CAREGIVER` see assigned homes only; `ELDER` self only | `EmotionalWellnessIntegrationTest`, `Phase4D` |
| `UserController` (`/api/users`, `/api/doctor/all-users`) | `@PreAuthorize("hasAnyRole('ADMIN','DOCTOR')")` | `UserService` filters directory for `DOCTOR` by assigned homes/residents | `ELDER`/`CAREGIVER` -> `403`; `DOCTOR` scoped | `Phase4BSecurityAndConsentIntegrationTest` |
| `AlertController` (`/api/alerts`, `/{id}/read`) | JWT + service scoping | `AlertService` filters via `ResidentAccessControlService` & checks `markAsRead` | Cross-resident/home/unassigned doctor -> `403` | `Phase4DFinalSecurityIntegrationTest` |
| `MedicationController` (`/board`, `/prescriptions/**`, `/doses/**`) | `@PreAuthorize("hasAnyRole('CAREGIVER','DOCTOR','ADMIN')")` on writes | `MedicationService` enforces `ResidentAccessControlService` on board, create, stop & doses | `ELDER` denied prescription writes; cross-home/unassigned doctor -> `403` | `Phase4DFinalSecurityIntegrationTest` |
| `MemoryGameController` (`/sessions`, `/resident/{id}/**`, `/elder-home/{id}/elders`, `/invites`) | `assertCanAccessResident` & `assertCanAccessElderHome` | `MemoryGameService` (`assertUserCanAccessResident` for `DOCTOR`) | Cross-home elder/caregiver/unassigned doctor -> `403` | `MemoryGameIntegrationTest`, `Phase4DFinalSecurityIntegrationTest` |
| `MetabolicAssessmentController` | `assertCanAccessResident` on all 5 resident endpoints | `MetabolicAssessmentService` (`assertUserCanAccessResident` for `DOCTOR`) | Cross-home/unassigned doctor/other elder -> `403` | `MetabolicAssessmentIntegrationTest`, `Phase4D` |
| `CognitiveAssessmentController` | `assertCanAccessResident` on start, pending, submit & history | `CognitiveAssessmentService` (`enforceResidentAccess` + `assertUserCanAccessResident` for `DOCTOR`) | Cross-home/unassigned doctor/other elder -> `403` | `CognitiveAssessmentSecurityIntegrationTest`, `Phase4D` |
| `ElderHomeController` & `DoctorAssignmentController` | Role restrictions in `SecurityConfig` & `@PreAuthorize("hasRole('ADMIN')")` | `DoctorAssignmentController` | Non-`ADMIN` denied assignment changes -> `403` | `Phase4BSecurityAndConsentIntegrationTest`, `Phase4D` |
