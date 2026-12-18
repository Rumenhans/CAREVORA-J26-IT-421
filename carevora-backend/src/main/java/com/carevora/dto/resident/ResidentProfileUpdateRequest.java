package com.carevora.dto.resident;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ResidentProfileUpdateRequest {
    private String fullName;
    private Integer age;
    private String gender;
    private String roomNumber;
    private Integer educationYears;
    private String bloodGroup;
    private String homeGuardianName;
    private String homeGuardianRelationship;
    private String homeGuardianPhone;
    private String emergencyContactName;
    private String emergencyContactPhone;
    private String medicalConditions;
    private String allergies;
    private String assignedCaregiverName;
    private String pastOccupation;
    private String additionalNotes;
}
