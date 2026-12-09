package app.omux.android;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;

public final class TerminalDraftsTest {
    @Test
    public void reopeningKeepsEachTerminalsOwnDraft() {
        TerminalDrafts drafts = new TerminalDrafts();
        drafts.update("a", "echo draft A");
        assertNull(drafts.get("b"));

        drafts.update("b", "echo draft B");
        assertEquals("echo draft A", drafts.get("a").text);
        assertEquals("echo draft B", drafts.get("b").text);

        drafts.update("a", "");
        assertNull(drafts.get("a"));
        assertEquals("echo draft B", drafts.get("b").text);
    }

    @Test
    public void confirmationClearsOnlyTheSubmittedTerminal() {
        TerminalDrafts drafts = new TerminalDrafts();
        drafts.update("a", "echo draft A");
        TerminalDrafts.Draft submitted = drafts.get("a");
        drafts.update("b", "echo draft B");

        assertFalse(drafts.confirmed("a", null));
        assertSame(submitted, drafts.get("a"));
        assertTrue(drafts.confirmed("a", submitted));
        assertNull(drafts.get("a"));
        assertEquals("echo draft B", drafts.get("b").text);
    }

    @Test
    public void lateConfirmationPreservesANewEditEvenWithTheSameText() {
        TerminalDrafts drafts = new TerminalDrafts();
        drafts.update("a", "echo draft");
        TerminalDrafts.Draft submitted = drafts.get("a");

        drafts.update("a", "");
        drafts.update("a", "echo draft");

        assertFalse(drafts.confirmed("a", submitted));
        assertEquals("echo draft", drafts.get("a").text);
    }

    @Test
    public void disconnectClearsDraftsEvenIfAnotherMacHasTheSameTerminalId() {
        TerminalDrafts drafts = new TerminalDrafts();
        drafts.update("a", "echo first Mac");
        TerminalDrafts.Draft submitted = drafts.get("a");

        drafts.clear();
        assertNull(drafts.get("a"));
        drafts.update("a", "echo second Mac");
        assertFalse(drafts.confirmed("a", submitted));
        assertEquals("echo second Mac", drafts.get("a").text);
    }
}
