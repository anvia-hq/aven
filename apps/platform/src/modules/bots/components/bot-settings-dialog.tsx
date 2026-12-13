import { BOT_DESCRIPTION_MAX, BOT_INSTRUCTION_MAX, BOT_NAME_MAX } from "@aven/protocol/bots";
import { IconSettings, IconTrash } from "@tabler/icons-react";
import { useState, type ReactNode } from "react";

import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
  AlertDialogTrigger,
} from "@aven/ui/alert-dialog";
import { Button } from "@aven/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@aven/ui/dialog";
import { Form } from "@aven/ui/form";
import { Label } from "@aven/ui/label";
import { Textarea } from "@aven/ui/textarea";
import { TextField } from "@aven/ui/text-field";
import { Tooltip, TooltipContent, TooltipTrigger } from "@aven/ui/tooltip";

import { useBotForm } from "../hooks/use-bot-form";
import { useBots } from "../hooks/use-bots";
import type { Bot } from "../types";
import { BotAvatarPicker } from "./bot-avatar-picker";

export function BotSettingsDialog({
  bot,
  className,
  tooltip,
  children,
}: {
  bot: Bot;
  className?: string;
  tooltip?: ReactNode;
  children?: ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const triggerButton = (
    <Button
      variant="ghost"
      size={children ? "default" : "icon-sm"}
      aria-label="Bot settings"
      className={className}
    />
  );

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      {tooltip ? (
        <Tooltip>
          <TooltipTrigger render={<DialogTrigger render={triggerButton} />}>
            {children ?? <IconSettings />}
          </TooltipTrigger>
          <TooltipContent side="bottom" className="max-w-72">
            {tooltip}
          </TooltipContent>
        </Tooltip>
      ) : (
        <DialogTrigger render={triggerButton}>{children ?? <IconSettings />}</DialogTrigger>
      )}
      <DialogContent className="sm:max-w-lg">
        <BotSettingsForm bot={bot} onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function BotSettingsForm({ bot, onDone }: { bot: Bot; onDone: () => void }) {
  const form = useBotForm(bot, onDone);

  return (
    <Form ref={form.formRef} onSubmit={form.submit} className="flex flex-col gap-4">
      <DialogHeader>
        <DialogTitle>Bot settings</DialogTitle>
        <DialogDescription>
          Who the bot is. It follows the instruction in every chat; what it sends and how fast it
          types are its own.
        </DialogDescription>
      </DialogHeader>
      <BotAvatarPicker botId={bot.id} value={form.avatar} onChange={form.setAvatar} />
      <TextField
        label="Name"
        name="name"
        required
        autoComplete="off"
        maxLength={BOT_NAME_MAX}
        defaultValue={bot.name}
      />
      <TextField
        label="Description"
        name="description"
        autoComplete="off"
        maxLength={BOT_DESCRIPTION_MAX}
        placeholder="What it is for, in a line"
        defaultValue={bot.description}
      />
      <div className="flex flex-col gap-1">
        <Label htmlFor="bot-instruction">Instruction</Label>
        <Textarea
          id="bot-instruction"
          name="instruction"
          rows={5}
          maxLength={BOT_INSTRUCTION_MAX}
          placeholder="How it should talk, what it is like, what it should care about"
          defaultValue={bot.instruction}
        />
      </div>
      <DialogFooter className="sm:justify-between">
        {!bot.isMain && <DeleteBot bot={bot} />}
        <Button type="submit" disabled={form.submitting}>
          Save changes
        </Button>
      </DialogFooter>
    </Form>
  );
}

function DeleteBot({ bot }: { bot: Bot }) {
  const { remove } = useBots();

  return (
    <AlertDialog>
      <AlertDialogTrigger
        render={<Button type="button" variant="ghost" className="text-destructive" />}
      >
        <IconTrash />
        Delete bot
      </AlertDialogTrigger>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle>Delete {bot.name}?</AlertDialogTitle>
          <AlertDialogDescription>
            Its chat, schedules, goal and notes are deleted with it. This cannot be undone.
          </AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel>Cancel</AlertDialogCancel>
          <AlertDialogAction variant="destructive" onClick={() => void remove(bot)}>
            Delete bot
          </AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
}
