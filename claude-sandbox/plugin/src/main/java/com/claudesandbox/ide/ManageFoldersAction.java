package com.claudesandbox.ide;

import com.intellij.openapi.actionSystem.ActionUpdateThread;
import com.intellij.openapi.actionSystem.AnAction;
import com.intellij.openapi.actionSystem.AnActionEvent;
import com.intellij.openapi.project.DumbAware;
import com.intellij.openapi.util.SystemInfo;
import com.intellij.openapi.wm.ToolWindow;
import com.intellij.openapi.wm.ToolWindowManager;
import org.jetbrains.annotations.NotNull;

/** Button in der Haupt-Toolbar: blendet das Tool-Fenster „Claude Sandbox“ (Ordnerverwaltung) ein oder aus. */
public final class ManageFoldersAction extends AnAction implements DumbAware {

    @Override
    public @NotNull ActionUpdateThread getActionUpdateThread() {
        return ActionUpdateThread.BGT;
    }

    @Override
    public void update(@NotNull AnActionEvent e) {
        e.getPresentation().setEnabledAndVisible(SystemInfo.isWindows && e.getProject() != null);
    }

    @Override
    public void actionPerformed(@NotNull AnActionEvent e) {
        if (e.getProject() == null) {
            return;
        }
        ToolWindow tw = ToolWindowManager.getInstance(e.getProject()).getToolWindow("Claude Sandbox");
        if (tw == null) {
            return;
        }
        if (tw.isVisible()) {
            tw.hide(null);
        } else {
            tw.activate(null);
        }
    }
}
