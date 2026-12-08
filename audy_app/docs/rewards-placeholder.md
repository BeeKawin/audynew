# Caretaker rewards

- In **Caretaker → Assignments & Rewards**, select a child in the active care
  list, then choose **Add Rewards**. Enter a prize, activity and target count.
- The reward appears under **Student → Rewards → My Rewards** when the Student
  opens Rewards. The existing activity counters track progress from zero.
- The database permits up to three active rewards per child through this
  form. Retrying the same submission keeps a single reward.
- Assignments remain TBD.

Apply the `20261208055401_caretaker_create_student_reward.sql` migration
before releasing the updated Flutter app. This feature uses the existing
`child_rewards` table and needs no FastAPI changes.
