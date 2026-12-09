import { redirect } from "next/navigation";

// The affiliate overview moved into the Developer Dashboard.
export default function Partners() {
  redirect("/dashboard/affiliates");
}
