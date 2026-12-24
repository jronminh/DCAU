package org.dcau.installer;

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** One tree as described by script/manage/list.sh. */
final class Tree {
    static final String PARENT = "/data/local/chroot/";

    static final class Listing {
        final List<Tree> trees = new ArrayList<>();

        Tree find(String name) {
            for (Tree tree : trees) if (tree.name.equals(name)) return tree;
            return null;
        }
    }

    /** The lines that script/manage/info.sh prints about one tree. */
    static final class Info {
        private final Map<String, List<String>> values = new HashMap<>();

        List<String> all(String key) {
            List<String> found = values.get(key);
            return found == null ? new ArrayList<>() : found;
        }

        /** The first value, or empty. */
        String get(String key) {
            List<String> found = all(key);
            return found.isEmpty() ? "" : found.get(0);
        }

        /** Sessions besides the one of "launch --start". */
        int workloads() {
            int count = 0;
            for (String session : all("SESSION")) if (!session.endsWith(" --start")) count++;
            return count;
        }
    }

    final String name;
    String state = "unknown";
    String version = "";

    private Tree(String name) {
        this.name = name;
    }

    boolean on() {
        return state.equals("on");
    }

    boolean off() {
        return state.equals("off");
    }

    /** A tree of DCAU 0.1, whose launcher cannot stop a tree or take commands. */
    boolean old() {
        return state.startsWith("old");
    }

    boolean unfinished() {
        return state.equals("new") || state.equals("incomplete");
    }

    /** Whether script/setup/upgrade.sh would bring this tree to a newer version. */
    boolean olderThan(String other) {
        return !version.isEmpty() && number(version) < number(other);
    }

    String path() {
        return PARENT + name;
    }

    /** A shell command that runs the launcher of this tree. */
    static String launch(String name, String... arguments) {
        return Root.quote(PARENT + name + "/launch") + " " + Root.command(arguments);
    }

    /** Compares like upgrade.sh: 0.3.0-dev comes just before 0.3.0. */
    static int number(String version) {
        String[] parts = version.split("[.-]");
        int number = 0;
        for (int i = 0; i < 3; i++) {
            int part = 0;
            try {
                if (i < parts.length) part = Integer.parseInt(parts[i]);
            } catch (NumberFormatException ignored) {
                // Counts as 0.
            }
            number = number * 100 + part;
        }
        return number * 2 + (parts.length < 4 ? 1 : 0);
    }

    String stateText() {
        switch (state) {
            case "on":
                return "On";
            case "off":
                return "Off";
            case "busy":
                return "Busy";
            case "installing":
                return "Installing";
            case "new":
            case "incomplete":
                return "Installation not finished";
            case "old":
                return "Off · needs an upgrade";
            case "old-on":
                return "On · needs an upgrade";
            default:
                return "No DCAU launcher";
        }
    }

    static Listing parse(String output) throws IOException {
        Listing listing = new Listing();
        Tree tree = null;
        for (String[] line : lines(output)) {
            if (line[0].equals("TREE")) {
                tree = new Tree(line[1]);
                listing.trees.add(tree);
            } else if (tree != null && line[0].equals("STATE")) {
                tree.state = line[1];
            } else if (tree != null && line[0].equals("DCAU_VERSION")) {
                tree.version = line[1];
            }
        }
        return listing;
    }

    static Info parseInfo(String output) throws IOException {
        Info info = new Info();
        for (String[] line : lines(output)) {
            info.values.computeIfAbsent(line[0], key -> new ArrayList<>()).add(line[1]);
        }
        return info;
    }

    /** Splits KEY=value lines, which end with END when nothing is missing. */
    private static List<String[]> lines(String output) throws IOException {
        List<String[]> lines = new ArrayList<>();
        for (String line : output.split("\n")) {
            if (line.equals("END")) return lines;
            int split = line.indexOf('=');
            if (split >= 0) lines.add(new String[] {line.substring(0, split), line.substring(split + 1)});
        }
        throw new IOException("The trees could not be read:\n" + output);
    }
}
