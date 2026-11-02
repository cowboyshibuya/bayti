"use client";

import { useState, type FormEvent } from "react";
import { useMutation, useQuery } from "convex/react";
import { toast } from "sonner";
import { api } from "@/convex/_generated/api";
import type { Doc } from "@/convex/_generated/dataModel";
import { useHousehold } from "@/lib/household-context";
import { EXPENSE_CATEGORIES, type ExpenseCategory } from "@/lib/constants";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
  DialogTrigger,
} from "@/components/ui/dialog";
import { EntityForm, useSavedForm } from "@/components/shared/entity-form";
import { ConfirmDialog } from "@/components/shared/confirm-dialog";
import { EmptyState } from "@/components/shared/empty-state";
import { EntityCollection } from "@/components/shared/entity-collection";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Button } from "@/components/ui/button";
import { Card, CardHeader, CardTitle, CardContent } from "@/components/ui/card";
import {
  Table,
  TableHeader,
  TableBody,
  TableHead,
  TableRow,
  TableCell,
} from "@/components/ui/table";
import { Building2, Plus } from "lucide-react";

export function ProfilesSettings() {
  const { household, membership } = useHousehold();
  const profiles = useQuery(
    api.profiles.list,
    household ? { householdId: household._id } : "skip",
  );
  const remove = useMutation(api.profiles.remove);
  const [editing, setEditing] = useState<Doc<"profiles"> | null>(null);
  const [deleting, setDeleting] = useState<Doc<"profiles"> | null>(null);
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const canManage = ["admin", "adult"].includes(membership?.role ?? "");
  if (!household) return null;
  return (
    <Card className="rounded-2xl">
      <CardHeader className="flex-row items-center justify-between gap-3">
        <CardTitle className="flex items-center gap-2 text-sm">
          <Building2 className="size-4" />
          Providers & issuers
        </CardTitle>
        {canManage && (
          <Dialog>
            <DialogTrigger asChild>
              <Button size="sm" variant="outline">
                <Plus className="size-4" />
                Add profile
              </Button>
            </DialogTrigger>
            <DialogContent>
              <DialogHeader>
                <DialogTitle>Add profile</DialogTitle>
                <DialogDescription>
                  Reuse this provider, merchant, or issuer across bills,
                  expenses, and documents.
                </DialogDescription>
              </DialogHeader>
              <ProfileForm />
            </DialogContent>
          </Dialog>
        )}
      </CardHeader>
      <CardContent className="grid gap-4">
        <p className="text-sm text-muted-foreground">
          Saved household profiles appear as suggestions when you add an item.
        </p>
        {profiles === undefined ? (
          <p role="status" className="text-sm text-muted-foreground">
            Loading profiles…
          </p>
        ) : (
          <EntityCollection
            items={profiles}
            date={(p) => p.updatedAt}
            defaultDescending
          >
            {(rows) =>
              rows.length === 0 ? (
                <EmptyState
                  icon={Building2}
                  title="No profiles found"
                  description="Save a provider when adding an item, or add one here."
                />
              ) : (
                <Table>
                  <TableHeader>
                    <TableRow>
                      <TableHead>Name</TableHead>
                      <TableHead>Category</TableHead>
                      <TableHead>Contact</TableHead>
                      {canManage && (
                        <TableHead>
                          <span className="sr-only">Actions</span>
                        </TableHead>
                      )}
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {rows.map((p) => (
                      <TableRow key={p._id}>
                        <TableCell>
                          <span className="font-medium">{p.name}</span>
                          {p.defaultTitle && (
                            <p className="text-xs text-muted-foreground">
                              {p.defaultTitle}
                            </p>
                          )}
                        </TableCell>
                        <TableCell>{p.category || "—"}</TableCell>
                        <TableCell>{p.email || p.phone || "—"}</TableCell>
                        {canManage && (
                          <TableCell className="whitespace-nowrap">
                            <Button
                              size="sm"
                              variant="ghost"
                              onClick={() => setEditing(p)}
                              aria-label={`Edit ${p.name}`}
                            >
                              Edit
                            </Button>
                            <Button
                              size="sm"
                              variant="ghost"
                              onClick={() => {
                                setError(null);
                                setDeleting(p);
                              }}
                              aria-label={`Delete ${p.name}`}
                            >
                              Delete
                            </Button>
                          </TableCell>
                        )}
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              )
            }
          </EntityCollection>
        )}
        <Dialog
          open={Boolean(editing)}
          onOpenChange={(open) => {
            if (!open) setEditing(null);
          }}
        >
          <DialogContent>
            <DialogHeader>
              <DialogTitle>Edit profile</DialogTitle>
              <DialogDescription>
                Changes apply to future suggestions. Existing records keep their
                details.
              </DialogDescription>
            </DialogHeader>
            {editing && <ProfileForm key={editing._id} initial={editing} />}
          </DialogContent>
        </Dialog>
        <ConfirmDialog
          open={Boolean(deleting)}
          onOpenChange={(open) => {
            if (!open) setDeleting(null);
          }}
          title="Delete profile?"
          description={`Remove “${deleting?.name ?? "this profile"}” from saved suggestions? Existing bills, expenses, and documents are kept.`}
          actionLabel="Delete profile"
          pending={pending}
          error={error}
          onConfirm={async () => {
            if (!deleting || pending) return;
            setPending(true);
            try {
              await remove({
                householdId: household._id,
                profileId: deleting._id,
              });
              setDeleting(null);
              toast.success("Profile deleted");
            } catch (error) {
              setError(
                error instanceof Error
                  ? error.message
                  : "Could not delete profile.",
              );
            } finally {
              setPending(false);
            }
          }}
        />
      </CardContent>
    </Card>
  );
}

function ProfileForm({ initial }: { initial?: Doc<"profiles"> }) {
  const { household } = useHousehold();
  const saved = useSavedForm();
  const save = useMutation(api.profiles.save);
  const [name, setName] = useState(initial?.name ?? "");
  const [category, setCategory] = useState(initial?.category ?? "");
  const [title, setTitle] = useState(initial?.defaultTitle ?? "");
  const [email, setEmail] = useState(initial?.email ?? "");
  const [phone, setPhone] = useState(initial?.phone ?? "");
  const [website, setWebsite] = useState(initial?.website ?? "");
  const [notes, setNotes] = useState(initial?.notes ?? "");
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!household || pending) return;
    setPending(true);
    setError(null);
    try {
      await save({
        householdId: household._id,
        profileId: initial?._id,
        name,
        category: category ? (category as ExpenseCategory) : undefined,
        defaultTitle: title,
        email,
        phone,
        website,
        notes,
      });
      saved();
    } catch (error) {
      setError(
        error instanceof Error ? error.message : "Could not save profile.",
      );
    } finally {
      setPending(false);
    }
  }
  return (
    <EntityForm onSubmit={submit} pending={pending} error={error}>
      <div className="grid gap-2">
        <Label htmlFor="profile-name">Name</Label>
        <Input
          id="profile-name"
          value={name}
          onChange={(e) => setName(e.target.value)}
          required
          maxLength={140}
          placeholder="Carrefour"
        />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="profile-title">Suggested title</Label>
        <Input
          id="profile-title"
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          maxLength={140}
          placeholder="Optional default title"
        />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="profile-category">Expense category</Label>
        <select
          id="profile-category"
          className="h-11 rounded-xl border bg-popover px-3 text-sm"
          value={category}
          onChange={(e) => setCategory(e.target.value)}
        >
          <option value="">No default category</option>
          {EXPENSE_CATEGORIES.map((c) => (
            <option key={c}>{c}</option>
          ))}
        </select>
      </div>
      <div className="grid gap-3 sm:grid-cols-2">
        <div className="grid gap-2">
          <Label htmlFor="profile-email">Email</Label>
          <Input
            id="profile-email"
            type="email"
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            maxLength={254}
          />
        </div>
        <div className="grid gap-2">
          <Label htmlFor="profile-phone">Phone</Label>
          <Input
            id="profile-phone"
            type="tel"
            value={phone}
            onChange={(e) => setPhone(e.target.value)}
            maxLength={80}
          />
        </div>
      </div>
      <div className="grid gap-2">
        <Label htmlFor="profile-website">Website</Label>
        <Input
          id="profile-website"
          type="url"
          value={website}
          onChange={(e) => setWebsite(e.target.value)}
          maxLength={500}
        />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="profile-notes">Notes</Label>
        <Textarea
          id="profile-notes"
          value={notes}
          onChange={(e) => setNotes(e.target.value)}
          maxLength={2000}
        />
      </div>
      {error && (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      )}
      <Button type="submit" disabled={pending}>
        {pending ? "Saving…" : "Save profile"}
      </Button>
    </EntityForm>
  );
}
