package app.omux.android;

import java.util.HashMap;
import java.util.Map;

final class TerminalDrafts {
    static final class Draft {
        final String text;

        private Draft(String text) {
            this.text = text;
        }
    }

    private final Map<String, Draft> drafts = new HashMap<>();

    Draft get(String terminalId) {
        return drafts.get(terminalId);
    }

    void update(String terminalId, String text) {
        if (text.isEmpty()) drafts.remove(terminalId);
        else drafts.put(terminalId, new Draft(text));
    }

    boolean confirmed(String terminalId, Draft submitted) {
        // Use the submitted edit's identity so an acknowledgement cannot erase a newer edit.
        return submitted != null && drafts.remove(terminalId, submitted);
    }

    void clear() {
        drafts.clear();
    }
}
