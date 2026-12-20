package com.claudesandbox.ide;

import com.intellij.openapi.options.Configurable;
import com.intellij.ui.components.JBCheckBox;
import com.intellij.ui.components.JBTextField;
import com.intellij.util.ui.FormBuilder;
import org.jetbrains.annotations.Nls;
import org.jetbrains.annotations.Nullable;

import javax.swing.JComponent;
import javax.swing.JPanel;

/** Einstellungen unter Tools > Claude Sandbox. */
public final class SandboxConfigurable implements Configurable {
    private final JBTextField distro = new JBTextField();
    private final JBTextField user = new JBTextField();
    private final JBTextField command = new JBTextField();
    private final JBCheckBox readOnlyByDefault = new JBCheckBox("Neue Ordner standardmäßig schreibgeschützt einhängen");
    private final JBCheckBox externalWindow = new JBCheckBox("Claude in eigenem Fenster öffnen (statt im IDE-Terminal)");
    private final JBCheckBox autoMount = new JBCheckBox("Aktivierte Ordner beim Start der IDE automatisch einhängen");
    private JPanel panel;

    @Override
    public @Nls String getDisplayName() {
        return "Claude Sandbox";
    }

    @Override
    public @Nullable JComponent createComponent() {
        user.getEmptyText().setText("Standardbenutzer der Distribution");
        panel = FormBuilder.createFormBuilder()
                .addLabeledComponent("WSL-Distribution:", distro)
                .addLabeledComponent("Linux-Benutzer:", user)
                .addLabeledComponent("Startbefehl in der Sandbox:", command)
                .addComponent(readOnlyByDefault)
                .addComponent(externalWindow)
                .addComponent(autoMount)
                .addComponentFillVertically(new JPanel(), 0)
                .getPanel();
        reset();
        return panel;
    }

    @Override
    public boolean isModified() {
        SandboxSettings.State s = SandboxSettings.getInstance().getState();
        return !distro.getText().trim().equals(s.distro)
                || !user.getText().trim().equals(s.linuxUser)
                || !command.getText().trim().equals(s.claudeCommand)
                || readOnlyByDefault.isSelected() != s.readOnlyByDefault
                || externalWindow.isSelected() != s.externalWindow
                || autoMount.isSelected() != s.autoMountOnStart;
    }

    @Override
    public void apply() {
        SandboxSettings.State s = SandboxSettings.getInstance().getState();
        s.distro = distro.getText().trim().isEmpty() ? "ClaudeSandbox" : distro.getText().trim();
        s.linuxUser = user.getText().trim();
        s.claudeCommand = command.getText().trim().isEmpty() ? "claude" : command.getText().trim();
        s.readOnlyByDefault = readOnlyByDefault.isSelected();
        s.externalWindow = externalWindow.isSelected();
        s.autoMountOnStart = autoMount.isSelected();
        SandboxService.getInstance().invalidateEnv();
        SandboxService.getInstance().fireChanged();
    }

    @Override
    public void reset() {
        SandboxSettings.State s = SandboxSettings.getInstance().getState();
        distro.setText(s.distro);
        user.setText(s.linuxUser);
        command.setText(s.claudeCommand);
        readOnlyByDefault.setSelected(s.readOnlyByDefault);
        externalWindow.setSelected(s.externalWindow);
        autoMount.setSelected(s.autoMountOnStart);
    }
}
