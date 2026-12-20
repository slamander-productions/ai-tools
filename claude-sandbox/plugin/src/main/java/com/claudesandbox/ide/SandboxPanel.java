package com.claudesandbox.ide;

import com.intellij.icons.AllIcons;
import com.intellij.openapi.Disposable;
import com.intellij.openapi.actionSystem.ActionManager;
import com.intellij.openapi.actionSystem.ActionToolbar;
import com.intellij.openapi.actionSystem.ActionUpdateThread;
import com.intellij.openapi.actionSystem.AnActionEvent;
import com.intellij.openapi.actionSystem.DefaultActionGroup;
import com.intellij.openapi.application.ApplicationManager;
import com.intellij.openapi.application.ModalityState;
import com.intellij.openapi.fileChooser.FileChooser;
import com.intellij.openapi.fileChooser.FileChooserDescriptor;
import com.intellij.openapi.fileChooser.FileChooserDescriptorFactory;
import com.intellij.openapi.options.ShowSettingsUtil;
import com.intellij.openapi.project.DumbAwareAction;
import com.intellij.openapi.project.Project;
import com.intellij.openapi.ui.SimpleToolWindowPanel;
import com.intellij.openapi.vfs.LocalFileSystem;
import com.intellij.openapi.vfs.VirtualFile;
import com.intellij.ui.CheckboxTree;
import com.intellij.ui.CheckboxTreeBase;
import com.intellij.ui.CheckboxTreeListener;
import com.intellij.ui.CheckedTreeNode;
import com.intellij.ui.JBColor;
import com.intellij.ui.ScrollPaneFactory;
import com.intellij.ui.SimpleTextAttributes;
import com.intellij.ui.components.JBLabel;
import com.intellij.util.ui.JBUI;
import com.intellij.util.ui.UIUtil;
import com.intellij.util.ui.tree.TreeUtil;
import org.jetbrains.annotations.NotNull;

import javax.swing.JPanel;
import javax.swing.JTree;
import javax.swing.tree.DefaultTreeModel;
import javax.swing.tree.TreePath;
import java.awt.BorderLayout;
import java.nio.file.Files;
import java.nio.file.InvalidPathException;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.Enumeration;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Tool-Fenster: Baum der Ordner dieses Projekts. Der Baum beginnt beim Laufwerk (C:), darunter dieselben
 * Ordner wie in Windows. Ein Haken bedeutet: Diese Instanz will den Ordner in der Sandbox gemountet haben.
 * Die Auswahl steht im Projekt ({@code .sandbox/mounts.json}).
 */
final class SandboxPanel extends SimpleToolWindowPanel implements Disposable {

    /** Knoten im Baum. entry ist nur bei Ordnern gesetzt, die in der Liste stehen. */
    static final class MountNode extends CheckedTreeNode {
        final String label;
        final String path;
        SandboxSettings.MountEntry entry;

        MountNode(String label, String path) {
            super(null);
            this.label = label;
            this.path = path;
        }
    }

    private static final SimpleTextAttributes OK_ATTRS = new SimpleTextAttributes(
            SimpleTextAttributes.STYLE_PLAIN, new JBColor(0x368746, 0x5FAD65));
    private static final SimpleTextAttributes WARN_ATTRS = new SimpleTextAttributes(
            SimpleTextAttributes.STYLE_PLAIN, new JBColor(0xB07219, 0xD9A343));

    private final Project project;
    private final ProjectMounts projectMounts;
    private final Leases.Instance instance;
    private final CheckedTreeNode root = new CheckedTreeNode(null);
    private final CheckboxTree tree;
    private final JBLabel statusLabel = new JBLabel(" ");

    private volatile Map<String, Boolean> mounted = Map.of();
    private volatile Map<String, Integer> owners = Map.of();
    private volatile Set<String> missing = Set.of();
    private volatile SandboxService.Env env;

    SandboxPanel(Project project) {
        super(true, true);
        this.project = project;
        this.projectMounts = ProjectMounts.getInstance(project);
        this.instance = Leases.Instance.of(project);

        tree = new CheckboxTree(new CheckboxTree.CheckboxTreeCellRenderer() {
            @Override
            public void customizeRenderer(JTree t, Object value, boolean selected, boolean expanded,
                                          boolean leaf, int row, boolean hasFocus) {
                if (!(value instanceof MountNode n)) {
                    return;
                }
                getCheckbox().setVisible(n.entry != null);
                getTextRenderer().setIcon(AllIcons.Nodes.Folder);
                getTextRenderer().append(n.label, SimpleTextAttributes.REGULAR_ATTRIBUTES);
                if (n.entry == null) {
                    return;
                }
                getTextRenderer().append("   →  " + PathMapping.displayTarget(n.entry.windowsPath),
                        SimpleTextAttributes.GRAYED_ATTRIBUTES);
                if (n.entry.readOnly) {
                    getTextRenderer().append("   schreibgeschützt", WARN_ATTRS);
                }
                String win = PathMapping.normalize(n.entry.windowsPath);
                int count = owners.getOrDefault(Leases.key(win), 0);
                boolean mountedNow = isMounted(n.entry);
                if (missing.contains(win)) {
                    getTextRenderer().append("   Ordner fehlt", SimpleTextAttributes.ERROR_ATTRIBUTES);
                } else if (!n.entry.enabled) {
                    if (mountedNow && count > 0) {
                        getTextRenderer().append("   bleibt gemountet (andere Instanz)", WARN_ATTRS);
                    } else {
                        getTextRenderer().append("   getrennt", SimpleTextAttributes.GRAYED_ATTRIBUTES);
                    }
                } else if (mountedNow) {
                    getTextRenderer().append("   gemountet" + (count > 1 ? " · " + count + " Instanzen" : ""), OK_ATTRS);
                } else {
                    getTextRenderer().append("   nicht gemountet", WARN_ATTRS);
                }
            }
        }, root, new CheckboxTreeBase.CheckPolicy(false, false, false, false));
        tree.setRootVisible(false);
        tree.setShowsRootHandles(true);

        tree.addCheckboxTreeListener(new CheckboxTreeListener() {
            @Override
            public void nodeStateChanged(@NotNull CheckedTreeNode node) {
                if (node instanceof MountNode n && n.entry != null) {
                    n.entry.enabled = n.isChecked();
                    projectMounts.save();
                    applyAsync();
                }
            }
        });

        JPanel content = new JPanel(new BorderLayout());
        statusLabel.setBorder(JBUI.Borders.empty(4, 8));
        statusLabel.setForeground(UIUtil.getContextHelpForeground());
        content.add(statusLabel, BorderLayout.NORTH);
        content.add(ScrollPaneFactory.createScrollPane(tree, true), BorderLayout.CENTER);
        setContent(content);

        ActionToolbar toolbar = ActionManager.getInstance().createActionToolbar("ClaudeSandboxToolbar", createActions(), true);
        toolbar.setTargetComponent(this);
        setToolbar(toolbar.getComponent());

        SandboxService.getInstance().addListener(this::refreshAsync, this);
        rebuild();
        refreshAsync();
    }

    private DefaultActionGroup createActions() {
        DefaultActionGroup group = new DefaultActionGroup();
        group.add(new Act("Ordner hinzufügen…", "Windows-Ordner im Explorer wählen und in die Sandbox einhängen",
                AllIcons.General.Add, this::addFolders));
        group.add(new Act("Ausgewählte entfernen", "Ausgewählte Ordner aus diesem Projekt entfernen und trennen",
                AllIcons.General.Remove, this::removeSelected));
        group.add(new Act("Schreibschutz umschalten", "Ausgewählte Ordner schreibgeschützt oder schreibbar mounten",
                AllIcons.Actions.Edit, this::toggleReadOnly));
        group.addSeparator();
        group.add(new Act("Alle einhängen", "Alle Einträge dieses Projekts mounten", AllIcons.Actions.Execute, () -> setAll(true)));
        group.add(new Act("Alle trennen", "Alle Einträge dieses Projekts trennen (andere Instanzen behalten ihre)",
                AllIcons.Actions.Suspend, () -> setAll(false)));
        group.add(new Act("Aktualisieren", "Datei und Zustand neu einlesen", AllIcons.Actions.Refresh, this::reload));
        group.addSeparator();
        group.add(new Act("Einstellungen", "Distribution, Benutzer und Startbefehl", AllIcons.General.Settings,
                () -> ShowSettingsUtil.getInstance().showSettingsDialog(project, SandboxConfigurable.class)));
        return group;
    }

    /** Aktion aus einem Runnable, läuft auf dem EDT. */
    private static final class Act extends DumbAwareAction {
        private final Runnable action;

        Act(String text, String description, javax.swing.Icon icon, Runnable action) {
            super(text, description, icon);
            this.action = action;
        }

        @Override
        public @NotNull ActionUpdateThread getActionUpdateThread() {
            return ActionUpdateThread.BGT;
        }

        @Override
        public void actionPerformed(@NotNull AnActionEvent e) {
            action.run();
        }
    }

    // ---- Aktionen ----

    private void addFolders() {
        FileChooserDescriptor descriptor = FileChooserDescriptorFactory.createMultipleFoldersDescriptor()
                .withTitle("Windows-Ordner für die Sandbox wählen")
                .withDescription("Der Ordner wird mit gleicher Struktur unter ~ in der Sandbox eingehängt.");
        VirtualFile start = LocalFileSystem.getInstance().findFileByPath("C:/");
        FileChooser.chooseFiles(descriptor, project, start, files -> {
            List<String> rejected = new ArrayList<>();
            boolean readOnly = SandboxSettings.getInstance().getState().readOnlyByDefault;
            int added = 0;
            for (VirtualFile f : files) {
                String path = PathMapping.normalize(f.getPath());
                if (!PathMapping.isWindowsAbsolute(path)) {
                    rejected.add(path + " (kein Windows-Laufwerkspfad)");
                } else if (PathMapping.isDriveRoot(path) && path.charAt(0) == 'C') {
                    rejected.add(path + " (die Wurzel von C: würde das Home-Verzeichnis überdecken)");
                } else {
                    projectMounts.addMount(path, readOnly);
                    added++;
                }
            }
            if (!rejected.isEmpty()) {
                Notify.warn(project, "Nicht hinzugefügt:\n" + String.join("\n", rejected));
            }
            if (added > 0) {
                Notify.info(project, "Hinweis zur Claude App: Neue Chats lassen sich dort nur für Ordner anlegen, "
                        + "die gerade NICHT eingehängt sind. Eingehängte Windows-Ordner sind über den Windows-Weg "
                        + "(\\\\wsl.localhost) nicht lesbar, und die Ordnerprüfung der App schlägt dann fehl. "
                        + "Lege den Chat deshalb zuerst an, solange der Ordner ausgehängt ist (Häkchen entfernen oder "
                        + "\"Alle trennen\"), und hänge ihn danach ein. Bestehende Chats funktionieren weiterhin.");
            }
            projectMounts.save();
            rebuild();
            applyAsync();
        });
    }

    private void removeSelected() {
        List<SandboxSettings.MountEntry> selected = selectedEntries();
        if (selected.isEmpty()) {
            return;
        }
        projectMounts.mounts().removeAll(selected);
        projectMounts.save();
        rebuild();
        applyAsync(); // trennt, was keine andere Instanz braucht
    }

    private void toggleReadOnly() {
        List<SandboxSettings.MountEntry> selected = selectedEntries();
        if (selected.isEmpty()) {
            return;
        }
        for (SandboxSettings.MountEntry e : selected) {
            e.readOnly = !e.readOnly;
        }
        projectMounts.save();
        rebuild();
        applyAsync();
    }

    private void setAll(boolean enabled) {
        for (SandboxSettings.MountEntry e : projectMounts.mounts()) {
            e.enabled = enabled;
        }
        projectMounts.save();
        rebuild();
        applyAsync();
    }

    private void reload() {
        projectMounts.reload();
        rebuild();
        refreshAsync();
    }

    // ---- Zustand ----

    /** Gewünschten Zustand dieser Instanz herstellen (Hintergrund), danach neu einlesen. */
    private void applyAsync() {
        SandboxSettings.State snap = projectMounts.effectiveSnapshot();
        setStatus("Arbeite…");
        ApplicationManager.getApplication().executeOnPooledThread(() -> {
            List<String> notes = SandboxService.getInstance().syncInstance(instance, snap);
            if (!notes.isEmpty()) {
                Notify.warn(project, String.join("\n", notes));
            }
            refreshInternal();
        });
    }

    private void refreshAsync() {
        ApplicationManager.getApplication().executeOnPooledThread(this::refreshInternal);
    }

    /** Hintergrund-Thread: Zustand der Distribution und der Windows-Ordner einlesen. */
    private void refreshInternal() {
        SandboxSettings.State snap = projectMounts.effectiveSnapshot();
        String status;
        Map<String, Boolean> newMounted = Map.of();
        SandboxService.Env newEnv = null;
        Set<String> newMissing = new HashSet<>();
        for (SandboxSettings.MountEntry e : snap.mounts) {
            String win = PathMapping.normalize(e.windowsPath);
            try {
                if (!Files.isDirectory(Path.of(win))) {
                    newMissing.add(win);
                }
            } catch (InvalidPathException ex) {
                newMissing.add(win);
            }
        }
        try {
            SandboxService service = SandboxService.getInstance();
            if (!service.distroExists(snap.distro)) {
                status = "Distribution „" + snap.distro + "“ nicht gefunden";
            } else {
                newEnv = service.env(snap);
                newMounted = service.mountedTargets(snap);
                status = "Distribution " + snap.distro + " · Home " + newEnv.home();
            }
        } catch (SandboxService.SandboxException ex) {
            status = ex.getMessage();
        }
        mounted = newMounted;
        missing = newMissing;
        env = newEnv;
        owners = SandboxService.getInstance().ownerCounts(snap.distro);
        String finalStatus = status;
        ApplicationManager.getApplication().invokeLater(() -> {
            setStatus(finalStatus);
            tree.repaint();
        }, ModalityState.any());
    }

    private boolean isMounted(SandboxSettings.MountEntry e) {
        SandboxService.Env current = env;
        if (current == null) {
            return false;
        }
        return mounted.containsKey(PathMapping.linuxTarget(current.home(), e.windowsPath));
    }

    private void setStatus(String text) {
        statusLabel.setText(text);
        statusLabel.setToolTipText(text);
    }

    // ---- Baum ----

    /** Baut den Baum neu: Laufwerk, darunter jede Ordnerebene wie in Windows. Nur auf dem EDT. */
    private void rebuild() {
        root.removeAllChildren();
        Map<String, MountNode> nodes = new LinkedHashMap<>();
        List<SandboxSettings.MountEntry> entries = new ArrayList<>(projectMounts.mounts());
        entries.sort(Comparator.comparing(m -> PathMapping.normalize(m.windowsPath).toLowerCase()));
        for (SandboxSettings.MountEntry e : entries) {
            String path = PathMapping.normalize(e.windowsPath);
            MountNode parent = null;
            String key = "";
            for (String part : path.split("/")) {
                if (part.isEmpty()) {
                    continue;
                }
                key = key.isEmpty() ? part : key + "/" + part;
                MountNode node = nodes.get(key);
                if (node == null) {
                    node = new MountNode(part, key);
                    node.setChecked(false);
                    nodes.put(key, node);
                    (parent == null ? root : parent).add(node);
                }
                parent = node;
            }
            if (parent != null) {
                parent.entry = e;
                parent.setChecked(e.enabled);
            }
        }
        ((DefaultTreeModel) tree.getModel()).reload();
        TreeUtil.expandAll(tree);
    }

    /** Ausgewählte Einträge. Ein gewählter Zwischenordner zählt mit allen Einträgen darunter. */
    private List<SandboxSettings.MountEntry> selectedEntries() {
        List<SandboxSettings.MountEntry> result = new ArrayList<>();
        TreePath[] paths = tree.getSelectionPaths();
        if (paths == null) {
            return result;
        }
        for (TreePath p : paths) {
            collect((MountNode) p.getLastPathComponent(), result);
        }
        return result;
    }

    private static void collect(MountNode node, List<SandboxSettings.MountEntry> out) {
        if (node.entry != null && !out.contains(node.entry)) {
            out.add(node.entry);
        }
        Enumeration<?> children = node.children();
        while (children.hasMoreElements()) {
            collect((MountNode) children.nextElement(), out);
        }
    }

    @Override
    public void dispose() {
    }
}
