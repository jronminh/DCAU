package org.dcau.installer;

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

/** One tree as described by "device.sh list". */
final class Tree {
    static final String PARENT = "/data/local/chroot/";

    static final class Session {
        String id;
        String processes;
        String command;
    }

    static final class Listing {
        final List<Tree> trees = new ArrayList<>();
        final List<String> addresses = new ArrayList<>();

        Tree find(String name) {
            for (Tree tree : trees) if (tree.name.equals(name)) return tree;
            return null;
        }
    }

    final String name;
    String state = "unknown";
    String debian = "";
    String version = "";
    String revision = "";
    String user = "";
    boolean android;
    final List<Session> sessions = new ArrayList<>();
    final List<String> ssh = new ArrayList<>();

    private Tree(String name) {
        this.name = name;
    }

    boolean on() {
        return state.equals("on");
    }

    boolean off() {
        return state.equals("off");
    }

    /** DCAU 0.1, which cannot stop a tree or list its sessions. */
    boolean old() {
        return state.startsWith("old");
    }

    boolean unfinished() {
        return state.equals("new") || state.equals("incomplete");
    }

    String path() {
        return PARENT + name;
    }

    String launcher() {
        return path() + (old() ? "/dcau" : "/launch");
    }

    String stateText() {
        switch (state) {
            case "on":
                return sessions.size() == 1 ? "On · 1 session" : "On · " + sessions.size() + " sessions";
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
        boolean complete = false;
        for (String line : output.split("\n")) {
            if (line.equals("END")) complete = true;
            int split = line.indexOf('=');
            if (split < 0) continue;
            String value = line.substring(split + 1);
            String key = line.substring(0, split);
            if (key.equals("ADDRESS")) {
                listing.addresses.add(value);
            } else if (key.equals("TREE")) {
                tree = new Tree(value);
                listing.trees.add(tree);
            } else if (tree != null) {
                tree.set(key, value);
            }
        }
        if (!complete) throw new IOException("The list of trees could not be read:\n" + output);
        return listing;
    }

    private void set(String key, String value) {
        switch (key) {
            case "STATE":
                state = value;
                break;
            case "DEBIAN":
                debian = value;
                break;
            case "DCAU_VERSION":
                version = value;
                break;
            case "REVISION":
                revision = value;
                break;
            case "USER":
                if (value.matches("[a-z_][a-z0-9_-]*")) user = value;
                break;
            case "ANDROID":
                android = value.equals("yes");
                break;
            case "SSH":
                ssh.add(value);
                break;
            case "SESSION":
                String[] fields = value.split("\t", 3);
                if (fields.length < 3) break;
                Session session = new Session();
                session.id = fields[0];
                session.processes = fields[1];
                session.command = fields[2];
                sessions.add(session);
                break;
            default:
                break;
        }
    }
}
