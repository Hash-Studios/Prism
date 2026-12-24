import type { Metadata } from "next";
import { ContentPage } from "@/components/content-page";
import { Section } from "@/components/legal/section";
import { APP_NAME, CONTACT_EMAIL, OG_IMAGE, SITE_URL } from "@/lib/site-config";

const title = `Delete your account | ${APP_NAME}`;
const description = `How to delete your ${APP_NAME} account and its data, in the app or by email if you no longer have the app.`;

export const metadata: Metadata = {
  title,
  description,
  alternates: { canonical: "/delete-account" },
  openGraph: { url: `${SITE_URL}/delete-account`, title, description, images: [OG_IMAGE] },
  twitter: { card: "summary", title, description },
};

const link = "text-accent underline";

export default function DeleteAccountPage() {
  return (
    <ContentPage title="Delete your Prism account">
      <p>
        You can delete your {APP_NAME} account in the app, or by email if you no longer have the app. Hash Studios makes{" "}
        {APP_NAME} and handles both. You cannot undo a deletion.
      </p>

      <Section heading="In the app">
        <ol className="list-decimal space-y-1 pl-5">
          <li>Open Prism and go to your profile.</li>
          <li>Tap the menu button, then Settings.</li>
          <li>
            Tap Delete account. It is in the Account group near the top, or at the bottom of Settings in older versions.
          </li>
          <li>Confirm, then sign in again with Google or Apple.</li>
        </ol>
        <p>Deletion starts right away and can take a few minutes. Keep Prism open until it finishes.</p>
      </Section>

      <Section heading="By email">
        <p>
          Write to{" "}
          <a href={`mailto:${CONTACT_EMAIL}?subject=Delete%20my%20Prism%20account`} className={link}>
            {CONTACT_EMAIL}
          </a>{" "}
          with the subject &quot;Delete my Prism account&quot;. Send it from the email address you sign in with, so we
          can find the account. If you used Hide My Email from Apple, add your Prism username.
        </p>
        <p>We will delete your account data within 30 days.</p>
      </Section>

      <Section heading="What is deleted">
        <ul className="list-disc space-y-1 pl-5">
          <li>Your name, email address, profile photo, bio and username</li>
          <li>Your favourites, folders, follows and comments</li>
          <li>Your Prism Coins and coin history</li>
          <li>Your AI wallpaper history, and your Photo to wallpaper results</li>
          <li>Your draft setups, and uploads we did not accept</li>
        </ul>
      </Section>

      <Section heading="What stays">
        <ul className="list-disc space-y-1 pl-5">
          <li>
            Wallpapers and setups you uploaded. After you delete your account in the app, they stay in Prism under the
            name &quot;Deleted Account&quot;, without your photo or email address. To have
            them removed too, ask us by email instead of deleting in the app.
          </li>
          <li>Purchase history, which RevenueCat and your app store keep for their financial records.</li>
          <li>
            Our record of coin packs you bought and promo codes you used. It has your account ID, but not your name or
            email address.
          </li>
          <li>
            Analytics data and crash logs, for the times listed under Data Retention in the{" "}
            <a href="/privacy" className={link}>
              privacy policy
            </a>
            .
          </li>
        </ul>
      </Section>

      <Section heading="If you have a subscription">
        <p>
          Deleting your account does not cancel a subscription. It keeps billing until you cancel it in the App Store or
          Google Play.
        </p>
      </Section>
    </ContentPage>
  );
}
