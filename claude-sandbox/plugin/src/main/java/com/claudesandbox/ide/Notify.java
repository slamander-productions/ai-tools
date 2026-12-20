package com.claudesandbox.ide;

import com.intellij.notification.NotificationGroupManager;
import com.intellij.notification.NotificationType;
import com.intellij.openapi.project.Project;
import org.jetbrains.annotations.Nullable;

final class Notify {
    private Notify() {
    }

    static void info(@Nullable Project project, String message) {
        show(project, message, NotificationType.INFORMATION);
    }

    static void warn(@Nullable Project project, String message) {
        show(project, message, NotificationType.WARNING);
    }

    static void error(@Nullable Project project, String message) {
        show(project, message, NotificationType.ERROR);
    }

    private static void show(@Nullable Project project, String message, NotificationType type) {
        NotificationGroupManager.getInstance()
                .getNotificationGroup("Claude Sandbox")
                .createNotification("Claude Sandbox", message.replace("\n", "<br>"), type)
                .notify(project);
    }
}
