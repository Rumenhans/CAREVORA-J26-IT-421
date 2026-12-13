package com.carevora.service;

import com.carevora.dto.ApiResponse;
import com.carevora.entity.Alert;
import com.carevora.entity.User;
import com.carevora.enums.UserRole;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.AlertRepository;
import com.carevora.repository.UserRepository;
import com.carevora.security.ResidentAccessControlService;
import com.carevora.security.SecurityUtils;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Optional;

@Service
@RequiredArgsConstructor
public class AlertService {

    private final AlertRepository alertRepository;
    private final UserRepository userRepository;
    private final ResidentAccessControlService accessControlService;

    @Transactional(readOnly = true)
    public ApiResponse<List<Alert>> getAllAlerts() {
        List<Alert> all = alertRepository.findAllByOrderByCreatedAtDesc();
        Optional<User> currentUserOpt = SecurityUtils.getCurrentUser(userRepository);
        if (currentUserOpt.isEmpty()) {
            return ApiResponse.ok(List.of());
        }
        User currentUser = currentUserOpt.get();
        if (currentUser.getRole() == UserRole.ADMIN) {
            return ApiResponse.ok(all);
        }
        List<Alert> scoped = all.stream()
                .filter(a -> {
                    if (a.getResident() == null) return false;
                    try {
                        accessControlService.assertUserCanAccessResident(currentUser, a.getResident());
                        return true;
                    } catch (org.springframework.security.access.AccessDeniedException ex) {
                        return false;
                    }
                })
                .toList();
        return ApiResponse.ok(scoped);
    }

    @Transactional
    public ApiResponse<Alert> markAsRead(Long alertId) {
        Alert alert = alertRepository.findById(alertId)
                .orElseThrow(() -> new ResourceNotFoundException("Alert not found with id: " + alertId));
        if (alert.getResident() != null) {
            accessControlService.assertCanAccessResident(alert.getResident().getId());
        }
        alert.setIsRead(true);
        return ApiResponse.ok(alertRepository.save(alert), "Alert marked as read");
    }
}
