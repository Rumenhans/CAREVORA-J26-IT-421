# CAREVORA – Doctor Access Scoping Report (Phase 4D)

**Classification:** `VERIFIED`

## 1. Assignment Model & Repository

- [DoctorAssignment.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/entity/DoctorAssignment.java) (`doctor_assignments` table): links `doctorUser` (`User`) to an `elderHome` (facility scope) and/or a specific `resident` (resident scope), with `active`, `assignedByUserId`, and `assignedAtUtc`.
- [DoctorAssignmentRepository.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/repository/DoctorAssignmentRepository.java): provides `existsByDoctorUserIdAndResidentIdAndActiveTrue` and `existsByDoctorUserIdAndElderHomeIdAndActiveTrue`.
- [DoctorAssignmentController.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/controller/DoctorAssignmentController.java): `@PreAuthorize("hasRole('ADMIN')")` REST endpoints (`/api/admin/doctor-assignments`) to assign, inspect, and revoke doctor authorizations.
- [DataInitializer.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/config/DataInitializer.java): assigns seeded `dr.reed@carevora.com` **only** to `Serene Valley Senior Living` (Home 1) — `Golden Sunset Eldercare` (Home 2, Residents 3 & 4) is unassigned. Also seeds `admin@carevora.com` (`UserRole.ADMIN`).

## 2. Global Doctor Access Removal Across Services

Global `DOCTOR` bypasses were removed and replaced with `DoctorAssignment` verification across:
- `ResidentAccessControlService` (`assertCanAccessResident`, `assertUserCanAccessResident`, `assertCanAccessElderHome`, `filterAccessibleResidents`)
- `ResidentService` (`getAllResidents`, `getResidentById`)
- `UserService` (`getAllUsersForDoctor` — filters directory to assigned homes/residents only for `DOCTOR`; full view preserved for `ADMIN`)
- `SocialAuditService`, `AlertService`, `MedicationService`, `MemoryGameService`, `MetabolicAssessmentService`, and `CognitiveAssessmentService`.

## 3. Verified Integration Tests

- `EmotionalWellnessIntegrationTest::doctorCanViewOnlyAssignedResidents` — **PASSED** (`Dr. Reed` lists only Serene Valley; `GET /api/residents/3` returns `403`).
- `Phase4DFinalSecurityIntegrationTest::doctorScopedToAssignedFacilityAcrossAllControllers` — **PASSED** (`200` on Resident 1; `403` across all 8 Resident 3 / Home 2 endpoints).
- `Phase4DFinalSecurityIntegrationTest::adminDoctorAssignmentLifecyclePreserved` — **PASSED** (verifies `403` for non-ADMIN assignment attempt, `200` for ADMIN grant on Resident 3 while Resident 4 in the same home stays `403`, and `403` again upon revocation).
